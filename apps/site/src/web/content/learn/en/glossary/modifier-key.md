---
type: term
slug: modifier-key
locale: en
title: Modifier key
term: Modifier key
aliases: [modifier, mod]
category: input
summary: A modifier key is a key, such as Shift, Ctrl, Alt, AltGr or Command, that changes what other keys do while it is held or after it is pressed.
description: What modifier keys are, the three ways a modifier can be active, and how custom keyboards move modifiers to easier places.
related_terms: [shift-level, altgr, one-shot-key, mod-tap, home-row-mods, layer]
sources:
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: Mod-Tap
    url: https://docs.qmk.fm/mod_tap
    publisher: QMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Modifiers come in two families. Some pick a different character:
Shift and [AltGr](term:altgr) move a key to another
[shift level](term:shift-level), so `a` becomes `A` or `æ`. Others turn a key
into a command: Ctrl, Alt, the Windows key, and Command and Option on a Mac.
Ctrl+C copies instead of typing `c`.

The xkbcommon documentation names three ways a modifier can be active:

- **Depressed**: only while you hold it, like the usual Shift.
- **Latched**: from one press until the next non-modifier key, like a
  [one-shot key](term:one-shot-key).
- **Locked**: from one press until the next press, like Caps Lock.

On a standard keyboard the modifiers sit at the edges, so the little fingers
do most of the work and often stretch for them. Custom setups move them. A
[mod-tap](term:mod-tap) key is a modifier when held and a letter when tapped,
which is the idea behind [home-row mods](term:home-row-mods). Firmware such as
QMK does this inside the keyboard; [Ergoptia](page:ergoptia) does it in
software, for example making Caps Lock act as Ctrl when held.
