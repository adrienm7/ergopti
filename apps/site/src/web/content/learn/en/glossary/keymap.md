---
type: term
slug: keymap
locale: en
title: Keymap
term: Keymap
aliases: [key map, keyboard map, key mapping]
category: operating-systems
demo: keycode-inspector
summary: A keymap is the table that says what each key does, either inside the operating system or inside the keyboard's own firmware.
description: What a keymap is in XKB, QMK and ZMK, and how it differs from a keyboard layout.
related_terms: [keyboard-layout, xkb, qmk, zmk, layer, key-remapping]
sources:
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: Glossary of QMK Terms
    url: https://docs.qmk.fm/reference_glossary
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Keymaps & Behaviors
    url: https://zmk.dev/docs/keymaps
    publisher: ZMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The word is used in two places, and both meanings appear in this glossary.

**In the operating system.** On Linux, an [XKB](term:xkb) keymap is the full
description the system compiles from rules, models and layouts. It has four
parts: `xkb_keycodes` names the raw [keycodes](term:keycode), `xkb_types`
says how modifiers pick a [shift level](term:shift-level), `xkb_compat` sets
the actions of modifiers and special keys, and `xkb_symbols` gives each key
its [keysyms](term:keysym). Windows and macOS use the words "keyboard layout"
for their equivalent files, the [KLC file](term:klc-file) and the
[.keylayout file](term:keylayout-file).

**In keyboard firmware.** [QMK](term:qmk) defines a keymap as "an array of
keycodes mapped to a physical keyboard layout". It is a C array with one entry
per key and one table per [layer](term:layer). [ZMK](term:zmk) writes the same
idea in a devicetree `.keymap` file, where an entry such as `&kp A` presses A.
A firmware keymap travels with the keyboard: the computer only sees the
codes it sends.

A [keyboard layout](term:keyboard-layout) such as [QWERTY](term:qwerty) or
[Ergopti](term:ergopti) is the idea; a keymap is one concrete file that puts
it into effect.
