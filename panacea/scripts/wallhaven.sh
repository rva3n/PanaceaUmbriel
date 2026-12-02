#!/usr/bin/env bash
# Обои с Wallhaven для карусели выбора.
#
#   list [page]      -> id|миниатюра|полный_url|разрешение
#   get <id> <url>   -> скачать полный файл, напечатать локальный путь
#   thumb <id> <url> -> скачать/взять из кеша миниатюру, напечатать путь
#   active           -> id текущих обоев, если они лежат в кеше Wallhaven
#
# Без ключа API Wallhaven отдаёт только SFW (purity=100). Миниатюры кладём
# в кеш: Qt надёжнее читает локальные файлы, чем https-ссылки, а список из
# двух десятков картинок не должен тянуть полноразмерные оригиналы.
# Полный файл скачивается только при выборе обоев.
set -u

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/panacea/wallhaven"
THUMBS="$CACHE/thumbs"
CONF="${XDG_CONFIG_HOME:-$HOME/.config}/panacea"
STATE="$CONF/wallpaper"
API="https://wallhaven.cc/api/v1/search"
UA="panacea-umbriel/1.0"

usage() {
    echo "usage: wallhaven.sh list [page] | get <id> <url> | thumb <id> <url> | active" >&2
    exit 1
}

valid_id() {
    case "$1" in
        ''|*[!A-Za-z0-9]*) return 1 ;;
    esac
    return 0
}

current() {
    grep -m1 '^\$wallpaper' "$STATE" 2>/dev/null \
        | cut -d= -f2- | sed 's/^ *//; s/ *$//'
}

fetch_thumb() {
    local id="$1" src="$2" dst tmp
    valid_id "$id" && [ -n "$src" ] || return 1
    dst="$THUMBS/$id.jpg"
    [ -s "$dst" ] && return 0
    tmp="$(mktemp "$THUMBS/.$id.XXXXXX")" || return 1
    if curl -fsSL --max-time 20 -A "$UA" -o "$tmp" "$src" && [ -s "$tmp" ]; then
        mv -f "$tmp" "$dst"
    else
        rm -f "$tmp"
        return 1
    fi
}

cmd_list() {
    command -v jq >/dev/null 2>&1 || { echo "wallhaven: нужен jq" >&2; exit 1; }
    command -v curl >/dev/null 2>&1 || { echo "wallhaven: нужен curl" >&2; exit 1; }
    mkdir -p "$THUMBS" || exit 1

    local page="${1:-1}" url ids=() thumbs=() full=() res=() raw tsv
    case "$page" in ''|*[!0-9]*) page=1 ;; esac
    url="$API?sorting=random&purity=100&atleast=1920x1080&ratios=16x9"
    [ "$page" -gt 1 ] && url="$url&page=$page"

    raw="$(mktemp)" || exit 1
    tsv="$(mktemp)" || { rm -f "$raw"; exit 1; }
    # shellcheck disable=SC2064
    trap "rm -f '$raw' '$tsv'" EXIT

    curl -fsSL --max-time 25 -A "$UA" -o "$raw" "$url" \
        || { echo "wallhaven: запрос не удался" >&2; exit 1; }
    jq -e '.data | type == "array"' "$raw" >/dev/null 2>&1 \
        || { echo "wallhaven: некорректный ответ" >&2; exit 1; }
    jq -r '.data[] | [.id, .thumbs.large, .path, .resolution] | @tsv' "$raw" > "$tsv" \
        || { echo "wallhaven: не удалось разобрать ответ" >&2; exit 1; }

    local id thumb path resolution
    while IFS=$'\t' read -r id thumb path resolution; do
        [ -n "$id" ] || continue
        ids+=("$id"); thumbs+=("$thumb"); full+=("$path"); res+=("$resolution")
    done < "$tsv"

    [ "${#ids[@]}" -gt 0 ] || { echo "wallhaven: пустой список" >&2; exit 1; }

    # Качаем миниатюры параллельно: последовательный curl на 24 картинки
    # задерживал открытие карусели на несколько секунд.
    local pids=() pid i
    for i in "${!ids[@]}"; do
        fetch_thumb "${ids[$i]}" "${thumbs[$i]}" &
        pids+=("$!")
    done
    for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || true; done

    local local_thumb
    for i in "${!ids[@]}"; do
        local_thumb="$THUMBS/${ids[$i]}.jpg"
        [ -s "$local_thumb" ] || local_thumb=""
        printf '%s|%s|%s|%s\n' "${ids[$i]}" "$local_thumb" "${full[$i]}" "${res[$i]}"
    done
}

cmd_get() {
    local id="${1:-}" src="${2:-}" dst tmp
    [ -n "$id" ] && [ -n "$src" ] || usage
    valid_id "$id" || { echo "wallhaven: некорректный id" >&2; exit 1; }
    mkdir -p "$CACHE" || exit 1
    dst="$CACHE/$id.jpg"
    tmp="$(mktemp "$CACHE/.$id.XXXXXX")" || exit 1
    if curl -fsSL --max-time 90 -A "$UA" -o "$tmp" "$src" && [ -s "$tmp" ]; then
        mv -f "$tmp" "$dst" || { rm -f "$tmp"; exit 1; }
        printf '%s\n' "$dst"
    else
        rm -f "$tmp"
        echo "wallhaven: не удалось скачать обои" >&2
        exit 1
    fi
}

cmd_thumb() {
    local id="${1:-}" src="${2:-}"
    [ -n "$id" ] && [ -n "$src" ] || usage
    valid_id "$id" || { echo "wallhaven: некорректный id" >&2; exit 1; }
    mkdir -p "$THUMBS" || exit 1
    fetch_thumb "$id" "$src" || { echo "wallhaven: не удалось скачать миниатюру" >&2; exit 1; }
    printf '%s\n' "$THUMBS/$id.jpg"
}

cmd_active() {
    local cur base
    cur="$(current)"
    case "$cur" in
        "$CACHE"/*.jpg)
            base="${cur##*/}"
            printf '%s\n' "${base%.jpg}"
            ;;
    esac
}

case "${1:-}" in
    list)   shift; cmd_list "${1:-1}" ;;
    get)    shift; cmd_get "${1:-}" "${2:-}" ;;
    thumb)  shift; cmd_thumb "${1:-}" "${2:-}" ;;
    active) cmd_active ;;
    *)      usage ;;
esac
