<!-- docs/guides/import/kanata.md -->

# Import remaps from Kanata (Windows, macOS, Linux)

## Export

Drop your `.kbd` configuration.

## What Ergoptia can reproduce

- `tap-hold` and its `-press`, `-release`, `-next` variants on the keys of the first `deflayer`, through `defalias` names too.
- Holds of one or several modifiers (`multi lctl lsft`) and of a layer.
- Plain key remaps (`caps` to `esc`).

## What it cannot

- Home-row mods and every other remap on letters.
- Layers other than navigation, `macro`, `multi` actions that type, `defchords`.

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
