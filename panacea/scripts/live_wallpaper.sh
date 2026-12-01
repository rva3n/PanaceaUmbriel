#!/bin/bash
# Живые обои: видео вместо картинки на фоне рабочего стола.
#
#   dir            -> печатает каталог живых обоев (создав его)
#   list           -> строки  имя|постер|активны(yes|no)|путь
#   set <путь|имя> -> поставить видео фоном
#   stop           -> вернуть обычные обои
#   state          -> печатает путь текущего видео или пусто
#   warm           -> догнать постеры для всех видео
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
    echo "usage: live_wallpaper.sh dir|list|set <video>|stop|state|warm" >&2
    exit 1
    ;;
esac
