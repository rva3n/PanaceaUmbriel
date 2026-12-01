#!/usr/bin/env bash
# Deploy the Umbriel-ported Panacea shell from the fork into ~/.config/panacea.
# Minimal install only: the shell tree, helpers, and wallpapers. No Hyprland
# dotfiles, no SDDM/GRUB themes, no keybind writes.
set -euo pipefail

SRC="${SRC:-$(cd "$(dirname "$0")" && pwd)}"
DST="${DST:-$HOME/.config/panacea}"

mkdir -p "$DST" "$HOME/.config/quickshell" "$HOME/.local/bin" \
         "$DST/wallpapers" "$DST/wallpapers/live"

# Shell tree (keep existing settings.json if the user changed it)
if [ -f "$DST/settings.json" ]; then
    cp -a "$DST/settings.json" "/tmp/panacea-settings.$$"
fi
rsync -a "$SRC/panacea/." "$DST/"
if [ -f "/tmp/panacea-settings.$$" ]; then
    cp -a "/tmp/panacea-settings.$$" "$DST/settings.json"
    rm -f "/tmp/panacea-settings.$$"
fi

# Quickshell config name
ln -sfn "$DST" "$HOME/.config/quickshell/panacea"

# Helpers referenced by the shell
if [ -d "$SRC/bin" ]; then
    cp -a "$SRC"/bin/* "$HOME/.local/bin/" 2>/dev/null || true
fi
chmod +x "$DST"/scripts/*.sh "$DST"/scripts/*.py 2>/dev/null || true
chmod +x "$HOME"/.local/bin/* 2>/dev/null || true

# Bundled wallpapers (Umbriel root used by themes.sh)
if [ -d "$SRC/wallpapers" ]; then
    cp -an "$SRC"/wallpapers/*.jpg "$DST/wallpapers/" 2>/dev/null || true
    cp -an "$SRC"/wallpapers/*.png "$DST/wallpapers/" 2>/dev/null || true
fi

# Seed the Umbriel wallpaper state with the first bundled image (no hyprpaper)
if [ ! -s "$DST/wallpaper" ]; then
    first="$(find "$DST/wallpapers" -maxdepth 1 -type f \( -name '*.jpg' -o -name '*.png' \) | sort | head -1)"
    [ -n "$first" ] && printf '$wallpaper = %s\n' "$first" > "$DST/wallpaper"
fi

echo "deployed: $DST"
echo "start:    PANACEA_SERVICE_PROCESS=1 $DST/scripts/start.sh"
