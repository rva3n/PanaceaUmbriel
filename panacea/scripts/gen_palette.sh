#!/usr/bin/env bash
# Палитра Material 3 Expressive из обоев (matugen).
#
#   gen_palette.sh <путь-к-обоям>
#
# Пишет ~/.cache/panacea/palette.json. Оболочка следит за файлом через
# FileView и перекрашивается на месте, без перезапуска.
#
# Ошибка matugen или битый JSON не должны ломать смену обоев: старый файл
# остаётся нетронутым, скрипт выходит с нулём.
set -u

WALL="${1:-}"
[ -n "$WALL" ] && [ -f "$WALL" ] || { echo "обои не найдены: ${WALL:-}" >&2; exit 1; }

CONF="${XDG_CONFIG_HOME:-$HOME/.config}/panacea"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/panacea"
TMP="$CACHE/palette.json.tmp"
OUT="$CACHE/palette.json"

mkdir -p "$CACHE" || exit 0

command -v matugen >/dev/null 2>&1 || exit 0

# Флаги повторяют [config] из matugen.toml: старые сборки matugen его
# секцию не читают. --prefer нужен без терминала: из обоев находится
# несколько цветов, и без выбранного предпочтения matugen падает.
#
# На почти монохромных обоях источником становится шум: matugen выбирает
# случайный оттенок (то зелёный, то синий). Для низкой насыщенности берём
# нейтральную схему, для цветных — tonal-spot: она сохраняет оттенок обоев.
# Expressive на красных обоях уводила primary в синий (#9fcaff), и плитки
# Wi-Fi/Bluetooth выглядели «неперекрашенными».
SAT="$(python3 - "$WALL" <<'PY' 2>/dev/null
from PIL import Image
import sys
try:
    h = Image.open(sys.argv[1]).convert('HSV').getchannel('S').histogram()
    total = sum(h) or 1
    print(sum(i * c for i, c in enumerate(h)) / total / 255.0)
except Exception:
    print(1.0)
PY
)"
SAT="${SAT:-1}"

ARGS=(-c "$CONF/theme/matugen.toml" --mode dark -q)
if awk -v s="$SAT" 'BEGIN { exit !(s + 0 < 0.05) }'; then
    ARGS+=(-t scheme-neutral --prefer closest-to-fallback --fallback-color '#808080')
else
    ARGS+=(-t scheme-tonal-spot --prefer saturation)
fi

if ! matugen image "$WALL" "${ARGS[@]}" >/dev/null 2>&1; then
    rm -f "$TMP"
    exit 0
fi

if command -v jq >/dev/null 2>&1; then
    jq -e '.surface and .primary' "$TMP" >/dev/null 2>&1 || { rm -f "$TMP"; exit 0; }
else
    [ -s "$TMP" ] || { rm -f "$TMP"; exit 0; }
fi

mv -f "$TMP" "$OUT" || { rm -f "$TMP"; exit 0; }
exit 0
