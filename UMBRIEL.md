# Panacea on Umbriel

This branch (`umbriel`) is the upstream Panacea shell with a native Umbriel
backend. The shell tree is deployed to `~/.config/panacea`; Hyprland is not
installed and its config tree is not used.

## What was added
- `panacea/Compositor.qml`: `isUmbriel`, state from `umbriel windows/workspaces/outputs --json`,
  events from `umbriel subscribe windows,workspaces,outputs,submap,keyboard_layout`, actions via `umbriel msg`.
- Direct `Hyprland.*` leaks removed from `shell.qml`, `OverviewView.qml`, `Mascot.qml`.
- Hyprland-only writers (monitors, input, keybinds, opacity/vibrance) gated on
  `Compositor.isHyprland`; under Umbriel the pages are read-only or hidden.
- Wallpapers via `awww` + `~/.config/panacea/wallpaper`; live wallpaper via
  `mpvpaper` if installed (never hyprpaper).
- Night light via `wlsunset`; focus/close/restart helpers have Umbriel branches.
- `panacea/scripts/shot-full.sh` (full screenshot) and the keyboard-layout
  indicator follows `keyboard_layout` events.
- M3 palette from the current wallpaper via matugen:
  `panacea/scripts/gen_palette.sh` writes `~/.cache/panacea/palette.json`.
  Low-saturation wallpapers use `scheme-neutral`, color wallpapers
  `scheme-expressive`; the shell watches the file and recolors live.
- Google Sans Flex for body/display text; `fontFam` stays
  `JetBrainsMono Nerd Font` for Nerd icons. Fallback theme id is `m3`.
- `panacea/scripts/update.sh` refuses `apply` under Umbriel unless
  `PANACEA_UMBRIEL_UPDATE=1`; use this fork instead.

## Deploy
```bash
bash ~/panacea-umbriel/deploy-umbriel.sh
```
It copies `panacea/` to `~/.config/panacea`, symlinks
`~/.config/quickshell/panacea`, installs `bin/*` helpers and bundled
wallpapers, and preserves the existing `settings.json` and wallpaper state.
Restart the shell afterwards (`~/.config/panacea/scripts/restart.sh` or log out).

## Updating upstream
```bash
cd ~/panacea-umbriel
git fetch upstream
git rebase upstream/main
# resolve conflicts in panacea/Compositor.qml and panacea/shell.qml
/usr/lib/qt6/bin/qmllint panacea/Compositor.qml panacea/shell.qml
bash deploy-umbriel.sh
```
Do **not** run upstream `install.sh` or the in-shell updater under Umbriel; it
would replace the ported tree and install Hyprland dotfiles.

## Safety
- Never writes to `~/.config/umbriel`; the user's keybinds/config stay untouched.
- No Hyprland config is created; `~/.config/hypr` is not needed.
- Keybind editor is hidden under Umbriel; Panacea's Super+... actions are not
  installed into Umbriel. Add them manually if wanted.

## Autostart
Umbriel `~/.config/umbriel/config/autostart.toml` calls
`~/.local/bin/panacea-umbriel`, which starts `awww-daemon` and then
`PANACEA_SERVICE_PROCESS=1 ~/.config/panacea/scripts/start.sh`.
SDDM (Pixie theme) is independent and stays as the login screen.

## Requirements
`quickshell`, `awww`/`awww-daemon`, `wlsunset`, `jq`, `grim`, `slurp`,
`wf-recorder`, `cliphist`, `wl-clipboard`, `foot`, `swaylock`, `ffmpeg`,
`tesseract`. Optional: `mpvpaper` (live wallpapers), `voxtype` (voice).
No `hyprland`, `hyprpaper`, `hyprsunset`.
