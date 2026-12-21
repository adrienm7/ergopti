<!-- docs/guides/import/qmk.md -->

# Import remaps from QMK keymaps

## Export

Drop your `keymap.c`. Only the base layer is read.

## What Ergoptia can reproduce

- `MT()` and `LCTL_T()`-style mod-taps and `LT()` layer-taps whose tapped key is one Ergoptia's tap-hold knows (Escape, Space, Enter, Tab…).

## What it cannot

- Home-row mods (they tap letters), layer keys (`MO()`, `TG()`…), combos. These stay in the keyboard's firmware, which is where they work best.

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
