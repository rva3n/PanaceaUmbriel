#!/usr/bin/env bash
# Статичные обои под Umbriel.
#
#   set_wallpaper.sh <имя|путь>   поставить обои (awww)
#   set_wallpaper.sh --restore    вернуть последние запомненные
#
# Под Umbriel фон рисует awww (wlroots layer-shell): конфиг Hyprland и
# hyprpaper не участвуют. Текущий путь храним в ~/.config/panacea/wallpaper
# в прежнем формате «$wallpaper = <путь>» — его же читают оболочка и экран
# блокировки. Вне Umbriel просто отдаём управление штатному switch_theme.sh.
set -u

PATH="$PATH:/usr/bin:/usr/local/bin:$HOME/.local/bin:/bin:/opt/bin"
export PATH

CONF="${XDG_CONFIG_HOME:-$HOME/.config}/panacea"
STATE="$CONF/wallpaper"
WALL_DIR="$CONF/wallpapers"

is_umbriel() {
    [ -n "${UMBRIEL_SOCKET:-}" ] || [ "${XDG_CURRENT_DESKTOP,,}" = "umbriel" ]
}

resolve() {
    local n="$1"
    n="${n/#\~/$HOME}"
    [ -f "$n" ] && { printf '%s\n' "$n"; return 0; }
    find "$WALL_DIR" -maxdepth 2 -type f \
         \( -iname "$n.jpg" -o -iname "$n.jpeg" -o -iname "$n.png" -o -iname "$n.webp" \) \
         -print -quit 2>/dev/null | grep . && return 0
    return 1
}

current() {
    grep -m1 '^\$wallpaper' "$STATE" 2>/dev/null \
        | cut -d= -f2- | sed 's/^ *//; s/ *$//'
}

write_state() {
    mkdir -p "$(dirname "$STATE")"
    {
        printf '# Файл создаётся автоматически при смене обоев (Umbriel/awww).\n'
        printf '$wallpaper = %s\n' "$1"
    } > "$STATE"
}

apply_awww() {
    local wall="$1"
    command -v awww >/dev/null 2>&1 || { echo "awww не установлен" >&2; return 1; }
    # mpvpaper — чужой фоновый слой, свой гасим; hyprpaper не трогаем вовсе.
    pkill -x mpvpaper >/dev/null 2>&1 || true
    if ! pgrep -x awww-daemon >/dev/null 2>&1; then
        setsid awww-daemon >/dev/null 2>&1 &
        sleep 0.5
    fi
    awww img "$wall" >/dev/null 2>&1
}

# Вне Umbriel — прежняя схема, чтобы ничего не сломать.
if ! is_umbriel; then
    SW="$HOME/.config/hypr/scripts/switch_theme.sh"
    if [ -x "$SW" ]; then exec "$SW" "$@"; fi
    echo "switch_theme.sh не найден" >&2
    exit 1
fi

if [ "${1:-}" = "--restore" ]; then
    WALL="$(current)"
    [ -n "$WALL" ] && [ -f "$WALL" ] || exit 0
elif [ -n "${1:-}" ]; then
    WALL="$(resolve "$1")" || { echo "обои не найдены: $1" >&2; exit 1; }
else
    echo "usage: set_wallpaper.sh <имя|путь> | --restore" >&2
    exit 1
fi

WALL="${WALL/#\~/$HOME}"
[ -n "$WALL" ] && [ -f "$WALL" ] || { echo "обои не найдены: ${1:-}" >&2; exit 1; }

write_state "$WALL"
apply_awww "$WALL"
# Палитра из обоев: сбой matugen не должен отменять уже применённые обои.
"$CONF/scripts/gen_palette.sh" "$WALL" || true
