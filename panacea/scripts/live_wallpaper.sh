#!/bin/bash
# Живые обои: видео вместо картинки на фоне рабочего стола.
#
#   dir            -> печатает каталог живых обоев (создав его)
#   list           -> строки  имя|постер|активны(yes|no)|путь
#   set <путь|имя> -> поставить видео фоном
#   stop           -> вернуть обычные обои
#   state          -> печатает путь текущего видео или пусто
#   warm           -> догнать постеры для всех видео
#   feed|refresh   -> скачать видео из онлайн-ленты (liveFeedUrl в settings.json)
#
# Лента — это JSON по HTTP(S), а не разбор чужого сайта. Формат:
#   [{"name": "Ночной город", "url": "https://host/night.mp4"}, ...]
# или
#   {"videos": [{"name": "...", "url": "..."}, ...]}
# Расширения только .mp4/.webm/.mkv/.mov. Что скачано, записывается в
# .feed.json; при следующем обновлении удаляются лишь файлы из старого
# манифеста, поэтому свои видео в папке не трогаются.
#
# Под Umbriel играет mpvpaper (wlroots layer-shell), а статичный фон рисует
# awww. Своё состояние — в ~/.config/panacea/wallpaper; ~/.config/hypr не
# трогаем вообще. Если mpvpaper не установлен, «set» честно сообщает об этом.
# Вне Umbriel всё по-прежнему: hyprpaper/mpvpaper и wallpaper.conf.
set -u

is_umbriel() {
    [ -n "${UMBRIEL_SOCKET:-}" ] || [ "${XDG_CURRENT_DESKTOP,,}" = "umbriel" ]
}

THUMBS="${XDG_CACHE_HOME:-$HOME/.cache}/panacea/thumbs"

if is_umbriel; then
    CONF="${XDG_CONFIG_HOME:-$HOME/.config}/panacea"
    LIVE_DIR="$CONF/wallpapers/live"
    STATE="$CONF/wallpaper"
    SWITCH="$(dirname "$0")/set_wallpaper.sh"
else
    LIVE_DIR="$HOME/.config/hypr/wallpaper/live"
    STATE="$HOME/.config/hypr/wallpaper.conf"
    SWITCH="$HOME/.config/hypr/scripts/switch_theme.sh"
fi

mkdir -p "$LIVE_DIR"

SETTINGS="${XDG_CONFIG_HOME:-$HOME/.config}/panacea/settings.json"
FEED_MANIFEST="$LIVE_DIR/.feed.json"
FEED_LOCK="$LIVE_DIR/.feed.lock"
FEED_MAX_JSON=5242880        # 5 MiB на список
FEED_MAX_FILE=536870912      # 512 MiB на видео
FEED_MAX_COUNT=12

# Временные файлы ленты: EXIT-ловушка должна видеть их и после возврата из
# feed(), поэтому это не local.
FEED_TMP=""
FEED_PART=""

live_state() {
    grep -m1 '^\$live' "$STATE" 2>/dev/null | cut -d= -f2- | sed 's/^ *//; s/ *$//'
}
still_state() {
    grep -m1 '^\$wallpaper' "$STATE" 2>/dev/null | cut -d= -f2- | sed 's/^ *//; s/ *$//'
}

# Пишем $live, сохраняя строку с обычными обоями: к ней возвращаемся по stop.
save_live() {
    local v="$1" still
    still=$(still_state)
    if is_umbriel; then mkdir -p "$(dirname "$STATE")"; fi
    {
        printf '# Файл создаётся автоматически при смене обоев.\n'
        printf '$wallpaper = %s\n' "$still"
        [ -n "$v" ] && printf '$live = %s\n' "$v"
    } > "$STATE"
}

poster() {
    # Кадр из середины видео — превью для карусели. Кладём в общий кеш
    # миниатюр: карусель читает и картинки, и видео из одного места.
    local src="$1" name dst dur pos
    name=$(basename "$src"); name="${name%.*}.jpg"
    dst="$THUMBS/$name"
    if [ ! -f "$dst" ] || [ "$src" -nt "$dst" ]; then
        mkdir -p "$THUMBS"
        dur=$(ffprobe -v error -show_entries format=duration \
                      -of default=nw=1:nk=1 "$src" 2>/dev/null)
        pos=$(awk -v d="$dur" 'BEGIN{ if (d > 2) printf "%.1f", d/2; else print 0 }')
        ffmpeg -loglevel error -y -ss "$pos" -i "$src" -frames:v 1 \
               -vf "scale=1100:-1" -q:v 5 "$dst" </dev/null || return 1
    fi
    printf '%s\n' "$dst"
}

resolve() {
    local n="$1"
    n="${n/#\~/$HOME}"
    [ -f "$n" ] && { printf '%s\n' "$n"; return 0; }
    find "$LIVE_DIR" -maxdepth 1 -type f -iname "$n.*" -print -quit | grep . && return 0
    return 1
}

feed_slug() {
    # Имя из ленты -> безопасное имя файла. Слэши и «..» отвергаются до
    # этого шага, здесь остаётся только привести прочее к [a-z0-9_.-].
    printf '%s' "$1" \
        | tr '[:space:]' '_' \
        | sed 's/[^[:alnum:]_.-]/_/g; s/__*/_/g; s/^[._-]*//; s/[._-]*$//'
}

# feed: обновить ленту. Возвращает 0, только если весь список скачался.
feed() {
    local url page
    local final base ext raw_name fname in_url in_name part
    local old_entries old_files new_files new_entries
    local n=0 ok=0 bad=0 fail=0 sz

    url=$(jq -r '.liveFeedUrl // empty' "$SETTINGS" 2>/dev/null)
    if [ -z "$url" ]; then
        echo "лента не настроена: впишите адрес JSON в живых обоях" >&2
        return 1
    fi
    case "$url" in
        http://*|https://*) ;;
        *) echo "адрес ленты должен начинаться с http:// или https://" >&2; return 1 ;;
    esac
    command -v jq   >/dev/null 2>&1 || { echo "нужен jq" >&2; return 1; }
    command -v curl >/dev/null 2>&1 || { echo "нужен curl" >&2; return 1; }
    command -v flock >/dev/null 2>&1 || { echo "нужен flock" >&2; return 1; }

    mkdir -p "$LIVE_DIR"
    # Один updater за раз: две оболочки (или кнопка и таймер) не должны
    # писать в одни и те же .part.
    exec 9>"$FEED_LOCK" || return 1
    flock -n 9 || { echo "обновление ленты уже идёт" >&2; return 1; }

    FEED_TMP=$(mktemp "$LIVE_DIR/.feed.XXXXXX") || return 1
    trap 'rm -f "$FEED_TMP" "$FEED_PART"' EXIT

    echo "лента: читаю $url"
    if ! curl -m 20 -fsSL --max-filesize "$FEED_MAX_JSON" -o "$FEED_TMP" "$url"; then
        echo "не удалось скачать ленту" >&2
        return 1
    fi
    [ -s "$FEED_TMP" ] || { echo "лента пуста" >&2; return 1; }
    jq -e 'if type=="array" then true
           elif type=="object" and (.videos|type)=="array" then true
           else false end' "$FEED_TMP" >/dev/null 2>&1 || {
        echo "в ленте ожидается массив [..] или {\"videos\":[..]}" >&2
        return 1
    }

    page="${FEED_TMP}.list"
    jq -r 'if type=="array" then . else .videos end
           | .[]? | select(type=="object")
           | [(.name // "" | tostring), (.url // "" | tostring)] | @tsv' \
        "$FEED_TMP" > "$page" 2>/dev/null || {
        echo "не удалось разобрать список видео" >&2
        return 1
    }

    old_entries=$(jq -r '.files[]? | [(.file // ""), (.url // "")] | @tsv' \
                     "$FEED_MANIFEST" 2>/dev/null)
    old_files=$(printf '%s\n' "$old_entries" | cut -f1)
    new_files=""
    new_entries=""

    while IFS=$'\t' read -r in_name in_url; do
        [ "$n" -ge "$FEED_MAX_COUNT" ] && break
        n=$((n + 1))

        case "$in_url" in
            http://*|https://*) ;;
            *) echo "пропуск: адрес не http(s): $in_url" >&2; bad=$((bad + 1)); continue ;;
        esac

        base=${in_url%%\?*}; base=${base%%#*}; base=${base##*/}
        ext=${base##*.}
        ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
        case "$ext" in
            mp4|webm|mkv|mov) ;;
            *) echo "пропуск: не видео: $in_url" >&2; bad=$((bad + 1)); continue ;;
        esac

        raw_name="$in_name"
        [ -n "$raw_name" ] || raw_name="${base%.*}"
        case "$raw_name" in
            */*|*\\*|*..*) echo "пропуск: недопустимое имя: $raw_name" >&2
                           bad=$((bad + 1)); continue ;;
        esac
        # Имя могло прийти уже с расширением — второй раз не добавляем.
        case "$(printf '%s' "$raw_name" | tr '[:upper:]' '[:lower:]')" in
            *".$ext") raw_name="${raw_name%.*}" ;;
        esac
        fname=$(feed_slug "$raw_name")
        [ -n "$fname" ] || fname=$(feed_slug "${base%.*}")
        [ -n "$fname" ] || fname="video"

        # Не затираем чужой файл: если имя занято и оно не из старого
        # манифеста, берём следующее свободное.
        final="$fname.$ext"
        if [ -e "$LIVE_DIR/$final" ] && ! printf '%s\n' "$old_files" | grep -Fxq "$final"; then
            local i=2
            while [ -e "$LIVE_DIR/$fname-$i.$ext" ]; do i=$((i + 1)); done
            final="$fname-$i.$ext"
        fi
        while printf '%s\n' "$new_files" | grep -Fxq "$final"; do
            local i=2
            while printf '%s\n' "$new_files" | grep -Fxq "$fname-$i.$ext"; do i=$((i + 1)); done
            final="$fname-$i.$ext"
        done

        FEED_PART="$LIVE_DIR/.$final.part"
        rm -f "$FEED_PART"
        echo "лента: качаю $final"
        if ! curl -m 600 -fsSL --max-filesize "$FEED_MAX_FILE" \
                  -o "$FEED_PART" "$in_url"; then
            rm -f "$FEED_PART"
            echo "не удалось скачать: $in_url" >&2
            fail=$((fail + 1))
            continue
        fi
        sz=$(stat -c%s "$FEED_PART" 2>/dev/null || echo 0)
        if [ "$sz" -le 0 ] || [ "$sz" -gt "$FEED_MAX_FILE" ]; then
            rm -f "$FEED_PART"
            echo "пустой или слишком большой файл: $in_url" >&2
            fail=$((fail + 1))
            continue
        fi
        if ! mv -f "$FEED_PART" "$LIVE_DIR/$final"; then
            rm -f "$FEED_PART"
            echo "не удалось сохранить: $final" >&2
            fail=$((fail + 1))
            continue
        fi
        FEED_PART=""
        new_files="$new_files$final"$'\n'
        new_entries="$new_entries$final"$'\t'"$in_url"$'\n'
        ok=$((ok + 1))
        echo "скачано: $final ($sz байт)"
    done < "$page"
    rm -f "$page"

    if [ "$ok" -eq 0 ]; then
        echo "в ленте нечего скачивать" >&2
        return 1
    fi

    # Чистим управляемые файлы до записи манифеста, чтобы в нём не осталось
    # ссылок на уже удалённые. Пользовательские файлы в манифесте не
    # значатся и не трогаются никогда.
    if [ "$fail" -eq 0 ]; then
        printf '%s\n' "$old_files" | while IFS= read -r final; do
            [ -n "$final" ] || continue
            case "$final" in */*|*..*) continue ;; esac
            printf '%s\n' "$new_files" | grep -Fxq "$final" && continue
            rm -f -- "$LIVE_DIR/$final"
            rm -f -- "$THUMBS/${final%.*}.jpg"
            echo "удалено: $final"
        done
    else
        echo "часть видео не скачалась — лента обновлена не полностью" >&2
    fi

    # Манифест: новые файлы плюс старые управляемые, которые ещё на диске
    # (при частичном сбое их нельзя терять из учёта).
    {
        printf '%s' "$new_entries" | while IFS=$'\t' read -r final in_url; do
            [ -n "$final" ] && printf '%s\t%s\t%s\n' "$final" "${final%.*}" "$in_url"
        done
        printf '%s\n' "$old_entries" | while IFS=$'\t' read -r final in_url; do
            [ -n "$final" ] || continue
            printf '%s\n' "$new_files" | grep -Fxq "$final" && continue
            [ -f "$LIVE_DIR/$final" ] && printf '%s\t%s\t%s\n' "$final" "${final%.*}" "$in_url"
        done
    } > "$page"

    if ! jq -Rn --arg src "$url" '
            [inputs | select(length > 0) | split("\t")
             | {file: .[0], name: .[1], url: .[2]}]
            | {version: 1, source: $src, updated: (now | todate), files: .}' \
            < "$page" > "${FEED_MANIFEST}.tmp"; then
        rm -f "$page"
        echo "не удалось записать манифест" >&2
        return 1
    fi
    mv -f "${FEED_MANIFEST}.tmp" "$FEED_MANIFEST"
    rm -f "$page"

    # Постеры нужны сразу: карусель показывает кадр, а не пустую рамку.
    bash "$0" warm >/dev/null 2>&1 || true

    echo "готово: $ok видео из ленты, пропущено $bad"
    [ "$fail" -eq 0 ]
}

case "$1" in
dir)
    printf '%s\n' "$LIVE_DIR"
    ;;

state)
    live_state
    ;;

list)
    cur=$(live_state)
    find "$LIVE_DIR" -maxdepth 1 -type f \
         \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \) \
         | sort | while read -r v; do
        base=${v##*/}
        name=${base%.*}
        [ "$v" = "$cur" ] && act=yes || act=no
        # Постер отдаём, только если он уже готов: вытаскивать кадры из
        # десятков видео во время построения списка — это секунды ожидания,
        # их догоняет «warm».
        p="$THUMBS/$name.jpg"
        [ -f "$p" ] && [ ! "$v" -nt "$p" ] || p=""
        printf '%s|%s|%s|%s\n' "$name" "$p" "$act" "$v"
    done
    ;;

warm)
    find "$LIVE_DIR" -maxdepth 1 -type f \
         \( -iname '*.mp4' -o -iname '*.webm' -o -iname '*.mkv' -o -iname '*.mov' \) \
         | while read -r v; do poster "$v" >/dev/null; done
    ;;

feed|refresh)
    feed
    ;;

set)
    [ -z "${2:-}" ] && exit 1
    vid=$(resolve "$2") || { echo "не нашёл видео: $2" >&2; exit 1; }

    # Опции mpv идут БЕЗ двойных дефисов: mpvpaper передаёт строку своему
    # парсеру, и «--loop-inf» до mpv не доходил.
    MPV_OPTS="loop-file=inf keep-open=yes no-audio hwdec=auto-safe vo=gpu"

    if is_umbriel; then
        if ! command -v mpvpaper >/dev/null 2>&1; then
            echo "mpvpaper не установлен — живые обои недоступны" >&2
            exit 1
        fi
        pkill -x mpvpaper >/dev/null 2>&1
        sleep 0.2
        mons=$(umbriel outputs --json 2>/dev/null | jq -r '.[].name')
        [ -n "$mons" ] || mons='*'
        for M in $mons; do
            mpvpaper -f -p -l background -o "$MPV_OPTS" "$M" "$vid" >/dev/null 2>&1
        done
        save_live "$vid"
        exit 0
    fi

    pkill -x hyprpaper >/dev/null 2>&1
    pkill -x mpvpaper  >/dev/null 2>&1
    sleep 0.2

    # По одному экземпляру на монитор, а не один на всё через «*».
    mons=$(hyprctl monitors -j 2>/dev/null | jq -r '.[].name')
    [ -n "$mons" ] || mons='*'
    for M in $mons; do
        mpvpaper -f -p -l background -o "$MPV_OPTS" "$M" "$vid" >/dev/null 2>&1
    done

    save_live "$vid"
    ;;

stop)
    pkill -x mpvpaper >/dev/null 2>&1
    save_live ""
    # возвращаем ту картинку, что была до живых обоев
    [ -x "$SWITCH" ] && "$SWITCH" --restore >/dev/null 2>&1
    ;;

*)
    echo "usage: live_wallpaper.sh dir|list|set <video>|stop|state|warm|feed" >&2
    exit 1
    ;;
esac
