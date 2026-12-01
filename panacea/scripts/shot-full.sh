#!/bin/bash
# Full-screen screenshot: save, copy to clipboard, show Panacea's toast.
set -u

CFG="$HOME/.config/panacea"
DIR="${XDG_PICTURES_DIR:-$HOME/Pictures}/Screenshots"
mkdir -p "$DIR" || exit 1

OUT="$DIR/$(date +'Screenshot_%Y-%m-%d_%H-%M-%S').png"
grim "$OUT" || exit 1
wl-copy -t image/png < "$OUT"
qs -c "$CFG" ipc call pill shotCopied "$OUT" >/dev/null 2>&1
