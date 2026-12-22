<!-- docs/guides/import/autohotkey_remaps.md -->

# Import remaps from AutoHotkey remaps and hotkeys (Windows)

## Export

Drop your `.ahk` script: one file gets both reports, its hotstrings to import
and its remaps.

## What Ergoptia can reproduce

- One-key remaps such as `CapsLock::Esc` or `RAlt::RCtrl`.

## What it cannot

- Hotkeys with modifiers (`^j::…`) and hotkeys that run code: recreate them as Ergoptia shortcuts or workflows.

## How it works

Ergoptia's tap-hold settings work on a fixed set of keys (Escape, Tab, Caps
Lock, the Shift, Ctrl, Alt, AltGr and Windows/Command keys, Space, Enter,
Backspace, Delete, the menu key), tap one of its actions or the key itself,
and hold modifiers or the navigation layer. The import dialog (or
`npm run migrate -- <file>`) lists every remap of the file with what Ergoptia
can reproduce and why the rest cannot, and gives the `[tap_hold.keys.<key>]`
settings of the reproducible ones to copy into `tap_hold.toml` or to set from
the Tap-Hold menu. Nothing is changed for you: each driver's own writer owns
`tap_hold.toml`.
