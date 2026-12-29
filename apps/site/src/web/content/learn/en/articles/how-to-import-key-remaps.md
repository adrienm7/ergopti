---
type: article
slug: how-to-import-key-remaps
locale: en
title: How do you move your key remaps to Ergoptia?
summary: Ergoptia reads the remaps of Karabiner-Elements, Kanata, KMonad, keyd, xremap, AutoHotkey, PowerToys, QMK and ZMK. It reports which ones its tap-hold settings can reproduce and gives the settings to copy. It does not change your setup, and it cannot reproduce every remap.
description: What happens to your Karabiner, Kanata, keyd or QMK remaps when you switch to Ergoptia. Which ones can be reproduced and which ones cannot.
category: input
sources:
  - title: Importing from another app
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/README.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Hotstring import
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/hotstring-import.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from Karabiner-Elements
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/karabiner.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from Kanata
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/kanata.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from KMonad
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/kmonad.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from keyd
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/keyd.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from xremap
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/xremap.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import AutoHotkey remaps and hotkeys
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autohotkey_remaps.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from PowerToys Keyboard Manager
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/powertoys.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from QMK keymaps
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/qmk.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import remaps from ZMK keymaps
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/zmk.md
    publisher: Ergopti
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - key-remapping
  - tap-hold
  - mod-tap
  - layer-tap
  - layer
related:
  - article:what-are-home-row-mods
  - article:what-are-keyboard-layers
  - article:how-to-import-snippets
keywords:
  - import karabiner rules
  - kanata to ergoptia
  - qmk keymap import
pages:
  - ergoptia-features
---

[Remaps](term:key-remapping) are not hotstrings, so they are handled apart.
Ergoptia reads your remap file and tells you what its [tap-hold](term:tap-hold)
settings can reproduce. It works on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}.

## What does the report give you?

Drop the file on the import dialog, or run `npm run migrate -- <file>` from a
copy of the source code. Each remap is listed with either the settings to copy
or the reason it cannot be reproduced. Nothing is changed for you: you copy the
settings into `tap_hold.toml` or set them from the Tap-Hold menu.

## Which keys and actions can be reproduced?

Ergoptia's tap-hold settings work on a fixed set of keys. These are Escape, Tab,
Caps Lock, Shift, Ctrl, Alt, AltGr, the Windows or Command keys, Space, Enter,
Backspace, Delete and the menu key. A key can tap one of Ergoptia's actions, or
itself, and can hold modifiers or the navigation [layer](term:layer).

## What can you expect from each tool?

| Tool                                                              | System                | What can be reproduced                                        | What cannot                                                                           |
| ----------------------------------------------------------------- | --------------------- | ------------------------------------------------------------- | ------------------------------------------------------------------------------------- |
| [Karabiner-Elements](article:how-to-move-from-karabiner-elements) | macOS                 | Simple modifications, and tap-holds with a tap action         | Rules for one application or device, simultaneous keys, shell commands, mouse buttons |
| [Kanata](article:how-to-move-from-kanata)                         | Windows, macOS, Linux | `tap-hold` variants and plain remaps on the first layer       | Remaps on letters, layers other than navigation, macros, `defchords`                  |
| KMonad                                                            | Windows, macOS, Linux | `tap-hold` variants and plain remaps on the first layer       | Home-row mods, other layers, macros, sticky keys                                      |
| keyd                                                              | Linux                 | `[main]` lines such as `overload`, `layer(nav)` and `oneshot` | Other layers, chords, macros, commands                                                |
| xremap                                                            | Linux                 | `modmap` remaps, with `held` and `alone`                      | `keymap` shortcuts, entries limited to one application                                |
| [AutoHotkey](article:how-to-move-from-autohotkey)                 | Windows               | One-key remaps such as `CapsLock::Esc`                        | Hotkeys with modifiers, hotkeys that run code                                         |
| PowerToys Keyboard Manager                                        | Windows               | Key-to-key remaps                                             | Remaps to a shortcut or to text, shortcut remaps                                      |
| QMK                                                               | Firmware              | Mod-taps and layer-taps on keys in the list above             | Home-row mods, other layer keys, combos                                               |
| ZMK                                                               | Firmware              | `&mt` and `&lt` on keys in the list above                     | Home-row mods, other layer behaviors, combos                                          |

## Should you move firmware remaps at all?

[Home-row mods](article:what-are-home-row-mods), layers and combos in QMK or ZMK
run in the keyboard itself, so they follow the board to any computer. Keep them
there; the importer cannot reproduce them.

## What about Karabiner-Elements on a Mac?

Ergoptia drives its own tap-holds on macOS through Karabiner-Elements. Moving a
rule into Ergoptia's settings avoids two layers of rules on the same key.
