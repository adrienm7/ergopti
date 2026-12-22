<!-- docs/guides/import/karabiner.md -->

# Import remaps from Karabiner-Elements (macOS)

## Export

Drop `~/.config/karabiner/karabiner.json` (or a complex-modification rule file from `~/.config/karabiner/assets/complex_modifications`).

## What Ergoptia can reproduce

- Simple modifications (Caps Lock to Escape…).
- Complex modifications whose `to` holds a modifier or sets a variable and whose `to_if_alone` taps a key: tap-holds such as « Caps Lock: Ctrl held, Escape alone ».

## What it cannot

- Rules with `frontmost_application` or device conditions, `simultaneous` keys, shortcuts with mandatory modifiers, shell commands, mouse buttons.
- Note: on macOS, Ergoptia drives its tap-holds through Karabiner itself; importing your own rules into Ergoptia's settings avoids two layers fighting over the same key.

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
