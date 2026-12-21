---
type: term
slug: shift-level
locale: en
title: Shift level
term: Shift level
aliases: [level, key level, shift state]
category: input
demo: altgr-layer-demo
summary: A shift level is one of the characters a single key can type, chosen by which modifiers are held, such as a with no modifier and A with Shift.
description: What shift levels are, how XKB numbers them, and how layouts fill the first four levels of each key.
related_terms: [altgr, modifier-key, layer, dead-key, xkb, keyboard-layout]
sources:
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

One key can type several characters. The layout keeps them in an ordered list,
and the position in that list is the key's level. The xkbcommon documentation
gives the usual four for a Latin letter:

| Level | Modifiers     | Example |
| ----- | ------------- | ------- |
| 1     | none          | `a`     |
| 2     | Shift         | `A`     |
| 3     | AltGr         | `æ`     |
| 4     | Shift + AltGr | `Æ`     |

Levels are not always picked the same way for every key. The same
documentation notes that Caps Lock selects level 2 for letters such as `a` but
has no effect on a digit key, where Shift does.

Linux also has a fifth to eighth level behind a second modifier
(`ISO_Level5_Shift`), which few layouts use. Windows and macOS layout files
store the same idea under their own names.

Shift levels are a kind of [layer](term:layer) that the operating system
handles by itself. They work without any extra software, which is why a layout
such as [Ergopti](term:ergopti) puts its symbols on levels 3 and 4 of the
[AltGr](term:altgr) key.

::demo{name="altgr-layer-demo"}
