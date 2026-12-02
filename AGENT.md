# PanaceaUmbriel — agent handoff

## What this repo is
A fork of [EnsixD/Panacea](https://github.com/EnsixD/Panacea) ported to the
**Umbriel** compositor (wlroots, no Hyprland). The shell mechanics are
Panacea's: top pill/island, hover-expand, control centre, launcher, overview,
notifications, settings. The visual direction is **Android 17 / Pixel
Material 3 Expressive** — not Nothing, not ChromeOS layout.

Repository: https://github.com/rva3n/PanaceaUmbriel
Branches: `main` and `umbriel` are kept in sync; push both.

## Current state (latest `umbriel` branch)
- Native Umbriel backend in `panacea/Compositor.qml`: windows, workspaces,
  monitors, focus/move/close, layouts, overview, special workspaces,
  keyboard layout, events via `umbriel subscribe`.
- Hyprland-only config/keybind writers gated; **never writes to
  `~/.config/umbriel`**. The user's Umbriel keybinds are external and must stay
  untouched.
- Pixel/M3E restyle landed for settings, controls, launcher,
  notifications/toasts, overview, media, widgets, lock and greeter.
- Nothing cleanup: DotText is Google Sans, `themeNothing` removed, the
  Mascot component/toggle/config key are gone, and unconditional red
  literals now use M3 accent tokens.
- Wallhaven is the default wallpaper source (random SFW list, local tab,
  `panacea/scripts/wallhaven.sh`); filters/NSFW later.
- Live wallpaper online feed: `cfg.liveFeedUrl`/`liveFeedAuto`;
  `live_wallpaper.sh feed|refresh` accepts `[{name,url}]` or
  `{videos:[...]}`, atomic downloads, `.feed.json` manifest; mpvpaper 1.9
  installed. Feed URL is user-supplied; no scraping.
- AI UI simplified: provider tabs/webview/Agents removed; a gear in ChatView
  opens `SetLauncher` AI settings (`aiUrl`/`aiKey`/`aiModel`); settings.json
  is chmod 600.
- Tray status applets disabled; Discord publishes SNI and shows with Steam.
- - Icon decision: the full Material Symbols swap is rejected — 168 unique
  old codepoints, 361 sites (96 literal PUA chars), 2423 BMP overlaps and
  7 brand glyphs with no Material equivalent. Nerd MDI stays for icons;
  DotIcon weather uses Material Symbols Rounded. Fixed Discord's missing
  `0xF392` -> `0xF066F`.
- Settings cleanup: `uiSounds` is a real adapter key, `animBounce` default
  79, dead `colFg`/lock keys removed, defaultCfg now covers language,
  search, VPN prefs and all feat flags, stale Nothing comments fixed.
- Remaining: `nothing_*.png` local wallpapers (left intentionally),
  settings page trims, user's own features.
- M3 palette from the current wallpaper via matugen:
  `panacea/scripts/gen_palette.sh` → `~/.cache/panacea/palette.json`.
  Low-saturation wallpapers use `scheme-neutral`; colour wallpapers use
  `scheme-tonal-spot` (hue-preserving). The shell watches the file and recolors
  live. Expressive was rejected: it rotated warm wallpapers to a blue primary.
- Google Sans Flex is `fontBody`/`fontDisplay`; `fontFam` remains
  JetBrainsMono Nerd Font because it renders Nerd icons.
- `m3` is the fallback theme id; no hardcoded dark blue.
- SDDM theme `sddm/panacea` is installed system-wide on the reference PC;
  Pixie remains as fallback. Not part of `deploy-umbriel.sh`.
- Keybinds (Umbriel config, external): Mod+W wallpapers, Mod+Space launcher,
  Mod+Comma quick settings, Alt+Tab overview, Mod+V clipboard, Mod+Shift+P
  vault, Mod+P record, PrtSc region screenshot, Shift+PrtSc full screenshot,
  Mod+/ cheatsheet, Mod+E Luciole (unchanged).
- Ambxst is installed but stopped and not autostarted; it is not part of this
  project.

## Architecture / key files
- `panacea/Compositor.qml` — the only compositor abstraction. Umbriel branch:
  `isUmbriel`, `_umbriel*` state, `umbriel subscribe ...`, actions via
  `umbriel msg`. Niri/Hyprland branches must stay.
- `panacea/shell.qml` — main shell: pill/island, panels, settings adapter,
  palette tokens (`colBg`, `colFg`, `colOn`, `colPrimary`, containers,
  surfaces), font wiring, IPC handlers.
- `panacea/Themes.js` — fallback themes (`nothing`, `m3`).
- `panacea/theme/matugen.toml` + `palette.json.tmpl` — single-template matugen
  config; `gen_palette.sh` runs it.
- `panacea/scripts/set_wallpaper.sh` — awww + `gen_palette.sh`.
- `panacea/scripts/live_wallpaper.sh` — mpvpaper if present; never hyprpaper.
- `panacea/scripts/update.sh` — refuses `apply` under Umbriel unless
  `PANACEA_UMBRIEL_UPDATE=1`; upstream updates are not used.
- `deploy-umbriel.sh` — copies `panacea/` to `~/.config/panacea`, symlinks
  `~/.config/quickshell/panacea`, installs helpers/wallpapers; preserves
  `settings.json`.
- `UMBRIEL.md` — port notes; keep updated.

## Non-negotiable rules
1. **Keep Panacea mechanics and layout** unless the user explicitly asks for a
   layout change. This is a restyle, not a rewrite.
2. **Never write to `~/.config/umbriel`** (keybinds/config). The shell may read
   nothing from there; keybind editor stays hidden/disabled under Umbriel.
3. **No Hyprland dependency**; use `umbriel` CLI and `Compositor.qml`. Do not
   reinstall Hyprland or run upstream `install.sh`.
4. **Dynamic colours from the wallpaper** via matugen; no fixed blue/green.
   Low-saturation → neutral, colour → expressive.
5. `fontFam` must stay the Nerd font (icons); only `fontBody`/`fontDisplay`
   use Google Sans Flex.
6. Do not commit fonts or secrets. API keys (future AI settings) stay local
   with mode 600.
7. Update-safety: keep new features in `panacea/` of this fork; custom QML can
   live in `panacea/custom/` once a loader is added. The upstream in-shell
   updater is disabled.

## Build / deploy / test (reference PC)
```bash
cd ~/panacea-umbriel
bash deploy-umbriel.sh
pkill -x qs
setsid ~/.local/bin/panacea-umbriel >/tmp/panacea.log 2>&1 &
```
On a fresh PC create `~/.local/bin/panacea-umbriel`:
```sh
#!/bin/sh
export PATH="$HOME/.local/bin:$PATH"
pgrep -x awww-daemon >/dev/null || (setsid awww-daemon >/dev/null 2>&1 &)
exec env PANACEA_SERVICE_PROCESS=1 "$HOME/.config/panacea/scripts/start.sh"
```
Umbriel autostart (external, user-owned):
`~/.config/umbriel/config/autostart.toml` → `/home/<user>/.local/bin/panacea-umbriel`.
Do not edit the user's keybinds.

Verification:
- `umbriel config validate` → `config: ok`.
- `sha256sum -c ~/backups/umbriel-keybinds.sha` for the user's keybind/config
  (do not change them).
- `/usr/lib/qt6/bin/qmllint` on edited QML; `bash -n` on scripts.
- `/usr/bin/qs -c "$HOME/.config/panacea" ipc show` lists the pill target.
- `qs -c "$HOME/.config/panacea" ipc call pill <fn>` for panels.
- Screenshots: `grim /tmp/...png`; DPMS-off makes grim hang, so wake with
  `umbriel msg dpms-on` first.
- Palette: `jq '{surface,primary,on_surface}' ~/.cache/panacea/palette.json`;
  change wallpaper with `set_wallpaper.sh` and verify live recolor.

Known warning: the Arch `quickshell` package was built against Qt 6.12.0 while
the system has 6.12.1; it may crash. Rebuild the package if that happens.

## Design direction (Pixel Android 17 / M3 Expressive)
Reference: the user's Pixel screenshots in the chat (dark tonal surfaces, large
rounded cards, coloured icon circles, pill search, expressive toggles/sliders).
- Palette: matugen M3 roles; use `colPrimary`, `colOnPrimary`,
  `colPrimaryContainer`, `colOnPrimaryContainer`, `colSecondaryContainer`,
  `colSurfaceLow/High/Highest`, `colOutline`, `colInverseSurface`.
- Shapes: 28dp sheets/cards, 16–24dp cards/rows, full pills for controls.
- Typography: Google Sans Flex, weights 400/500/600; Material Symbols later.
- Elevation: tonal surfaces, soft shadows, 1dp outline-variant where needed.
- No Nothing monochrome/red, no ChromeOS bottom shelf.

## Next tasks (priority)
1. **P2 — palette everywhere**: replace hardcoded hex / Nothing literals in
   `lock.qml`, greeter (`shell.qml` ~734-742), `WidgetsView.qml` ~261-344.
   Use `col*` tokens; keep lock/greeter layout.
2. **P3 — Pixel component restyle** — done: settings primitives, controls,
   launcher/launchpad, notifications/toasts, overview, media card, widgets,
   lock/greeter. Keep for reference; no action needed.
3. **P4 — Material Symbols** (not done): font is installed; 183
   `String.fromCodePoint` sites use MDI/Nerd codepoints, so a font swap alone
   yields tofu. Add `iconFam` separate from `fontFam`; map name→Material
   codepoint and migrate one screen at a time (OSD/toasts, controls, settings,
   files, media, vault). Do not flip `fontFam` globally.
4. **P5 — remove Nothing-only** (partial): `DotText` now normal text,
   `themeNothing` removed, mascot hidden by default. Still to do:
   `DotIcon` weather, Mascot component/settings, `nothing_*.png` assets,
   red fallbacks, mono defaults.
5. **Later features** (mechanics untouched):
   - Pill click-to-expand — done (`cfg.pillExpandOnClick`, whole-row toggles).
   - App icons per workspace — done in OverviewView; pill dots unchanged.
   - Wallhaven — done (default SFW random list; filters/API key later).
   - Live wallpaper online feed — done; user supplies a JSON feed URL.
   - AI settings — done: OpenAI-compatible URL/model/key, gear in ChatView.
   - Discord tray — works via SNI; nm-applet/blueman autostart disabled.
   - Settings cleanup and the user's own features — not started.

## Git
```bash
git add -A
git commit -m "..."
git push origin umbriel
git push origin umbriel:main
```
The user wants changes pushed immediately. Do not force-push. Do not edit the
upstream README unless asked; `AGENT.md`/`UMBRIEL.md` are the working docs.

## User preferences
- Russian UI, Pixel Android 17 M3E look, dynamic wallpaper colours.
- Keep Panacea's mechanics; restyle only.
- Never touch the Umbriel keybind config.
- Screenshots are welcome; the user may be on a phone with the monitor dimmed
  (wlsunset), so `grim` output is unaffected by gamma and looks normal.
