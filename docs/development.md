<!-- docs/development.md -->

# Development

How to build and test each part of the repository, moved from the root README
(2026-12-20).

## Website (SvelteKit)

Requires **Node 22.22+** (or 24.15+ / 26+).

```bash
git clone https://github.com/adrienm7/ergopti.git
cd ergopti
npm install
npm run dev            # dev server at http://localhost:5173
npm run dev -- --open  # …and open the browser
npm run build          # production build (static site)
npm run preview        # preview the production build
```

The keyboard visualiser is built from scratch: a 16×7 grid of empty keys filled
from JSON according to the geometry, the active layer, and whether Ergopti+ is
enabled.

## Windows driver (AutoHotkey v2)

Install [AutoHotkey v2](https://www.autohotkey.com/), then run the driver
straight from the clone:

```powershell
AutoHotkey64.exe apps\ergoptia\src\windows\ErgoptiPlus.ahk
```

Source files are UTF-8 **with BOM** + LF — run `npm run test:ahk-encoding` after
editing `.ahk` files.

## macOS driver (Hammerspoon)

To iterate on the macOS driver from this clone without rebuilding the app:

1. Install stock [Hammerspoon](https://www.hammerspoon.org/) into `/Applications`.
2. From the repo root, run once:
   ```bash
   npm run install:hammerspoon
   ```
3. Launch Hammerspoon — the driver now boots from your local clone. After edits,
   press <kbd>Cmd</kbd>+<kbd>Ctrl</kbd>+<kbd>R</kbd> to reload.

The installer is idempotent; any pre-existing `~/.hammerspoon/init.lua` is backed
up first. **Don't run stock Hammerspoon and the bundled `Ergoptia.app` at the
same time** — they compete for the same event taps.

## Linux driver

The daemon lives in [`apps/ergoptia/src/linux/`](../apps/ergoptia/src/linux/)
(entry: `ergopti_hotstrings.lua`, launcher: `install/ergopti-hotstrings`). It runs
the tap-holds and the navigation layer itself, in its keyboard hook
(`platform/remap/`); no external remapper is needed.

**Runtime — LuaJIT.** The test suite runs on any Lua (`npm run test:linux` probes
`luajit`, then `lua5.4`, then `lua`), but the daemon binds `/dev/uinput`,
`nanosleep` and `libayatana-appindicator` through FFI, so LuaJIT is what actually
runs it.

**1. Dependencies**

```bash
bash apps/ergoptia/src/linux/install.sh             # deps, files, permissions, autostart
bash apps/ergoptia/src/linux/install.sh --no-deps   # …same, minus the package installs
```

| Package                         | Without it                                                                                                                                                                                                                                                         |
| ------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `luajit`                        | the launcher refuses to start                                                                                                                                                                                                                                      |
| `libnotify` (`notify-send`)     | the launcher refuses to start                                                                                                                                                                                                                                      |
| `libxkbcommon-tools` (`xkbcli`) | no keymap source on Wayland without XWayland, so the keyboard is refused; before libxkbcommon 1.8 (Ubuntu 24.04, Debian 12) the keymap is read from XWayland (`xkbcomp`) or compiled from the session's layout names (GNOME, Plasma, `XKB_DEFAULT_*`, `localectl`) |
| `libayatana-appindicator3`      | `--tray` has nothing to host the icon in                                                                                                                                                                                                                           |
| `lua-luv`                       | the installer requires it; a manually started minimal loop uses polling, and collected metrics stay in RAM without durable SQLite flushes                                                                                                                          |
| `lua-posix`                     | no `SIGTERM`/`SIGHUP` handlers, and no `stat()` polling to fall back on                                                                                                                                                                                            |
| `lua-lgi`                       | no typing-speed pill and no WebKit2GTK windows                                                                                                                                                                                                                     |
| `lua-filesystem`                | existence checks fall back from `stat()` to opening the path                                                                                                                                                                                                       |

`install.sh` installs every row, plus the WebKit2GTK typelib the tray's windows
are drawn with, and on GNOME the AppIndicator shell extension — GNOME shows no
tray icon without one (Ubuntu enables its own; Fedora and Debian GNOME do not). The tray and window backends are best effort — a headless
machine still gets working hotstrings — but each is re-probed after its package
is installed and reported when it stays unavailable. Every Lua library is loaded
through `pcall(require, …)`, so a bare box starts and silently does less rather
than failing. The Lua modules are installed as LuaJIT (Lua 5.1 ABI) builds —
`lua51-*` on Arch, `luajit-*` on openSUSE, `lua5.1-*` on Alpine and Fedora —
because the generic `lua-*` packages there are Lua 5.4 builds LuaJIT cannot
load. **Known limitation:** Fedora packages `lgi` for Lua 5.4 only, so there the
tray icon and hotstrings work but the tray's WebKit windows (settings, editor,
metrics) cannot open.

**2. Permissions** — this is where people get stuck

The daemon reads `/dev/input/eventN` and writes `/dev/uinput`, and a normal user
may do neither. `install.sh` handles it; re-run just that part (after a kernel
update, say) with:

```bash
bash apps/ergoptia/src/linux/install.sh --setup-perms
```

It adds you to **both** `input` and `uinput`, drops `uinput` into
`/etc/modules-load.d/`, and writes `/etc/udev/rules.d/99-ergopti-uinput.rules`:

```udev
KERNEL=="uinput", MODE="0660", GROUP="uinput", OPTIONS+="static_node=uinput"
```

`static_node=uinput` is **not** optional: `/dev/uinput` does not exist until the
module is loaded, so a rule without it matches nothing on a fresh boot and the
permissions look as though they were never applied. Log out and back in
afterwards — group membership is only read at session start. Note that `input`
grants read access to every keystroke of the session; that is what a hotstring
engine needs, and it is why `uaccess` is deliberately not used here.

**3. Run it from the clone**

```bash
cd apps/ergoptia/src/linux
luajit ergopti_hotstrings.lua --dry-run    # log matches, inject nothing
luajit ergopti_hotstrings.lua --tray       # the real thing, with a tray icon
```

`install/ergopti-hotstrings` does the same after exporting `LUA_PATH`, always from
the tree it lives in, even when a package is installed. With no `~/.config/ergoptia/hotstrings/`, the daemon
falls back to the TOML definitions bundled in `_shared/hotstrings/data/catalogue/`.

| Flag                      | Effect                                                                                            |
| ------------------------- | ------------------------------------------------------------------------------------------------- |
| `--config <path>`         | TOML file or directory (default `~/.config/ergoptia/hotstrings/`)                                 |
| `--device <path>`         | evdev device to listen on; auto-detected when omitted                                             |
| `--layout qwerty\|azerty` | INPUT layout, keycode → character (default: `$XKBLAYOUT`)                                         |
| `--keymap <path>`         | OUTPUT keymap dump, for a session whose layout cannot be probed                                   |
| `--tray`                  | system tray icon                                                                                  |
| `--no-grab`               | observe instead of grabbing — physical keys then interleave with an expansion and can scramble it |
| `--dry-run`               | log matches without injecting                                                                     |
| `--verbose`, `-v`         | log at debug level for that run                                                                   |
| `--help`, `-h`            | usage                                                                                             |

**4. Before trusting it on your own keyboard**

The driver is in <!-- platform-status:linux -->beta<!-- /platform-status --> and has never been validated on real hardware.
[`HARDWARE.md`](../apps/ergoptia/src/linux/HARDWARE.md) is the checklist for
everything CI cannot answer — capture under X11 and Wayland, the keymap dump, the
grab, the tray — and most of it is scripted:

```bash
bash apps/ergoptia/src/linux/tests/hardware/core/validate.sh
```

## Tests and quality gates

| Suite                     | Command                                                       |
| ------------------------- | ------------------------------------------------------------- |
| Site + cross-driver gates | `npm run test:js`                                             |
| macOS driver (Lua)        | `cd apps/ergoptia/src/macos && lua tests/run.lua`             |
| Windows driver (AHK)      | run `apps/ergoptia/src/windows/tests/run_all.ahk` with AHK v2 |
| Linux driver              | `npm run test:linux`                                          |

House rules: every bug fix ships with a regression test, and the shared
constants between drivers are pinned by single-source parity tests — see
[docs/memory/README.md](../docs/memory/README.md) for the accumulated engineering
knowledge.
