---
type: term
slug: altgr
locale: en
title: AltGr
term: AltGr
aliases: [Alt Gr, AltGraph, Alternate Graphic, right Alt, ISO Level 3 Shift]
category: input
demo: altgr-layer-demo
summary: AltGr is a modifier key, usually right of the space bar, that you hold to type a third set of characters, such as € or @, on the same keys.
description: What the AltGr key does on Windows, macOS and Linux, why Windows reads Ctrl+Alt as AltGr, and how layouts use it.
related_terms: [shift-level, modifier-key, dead-key, symbol-layer, layer]
sources:
  - title: Hotkeys
    url: https://www.autohotkey.com/docs/v2/Hotkeys.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: Enter characters with accent marks on Mac
    url: https://support.apple.com/guide/mac-help/enter-characters-with-accent-marks-on-mac-mh27474/mac
    publisher: Apple
    accessed: 2026-12-21
  - title: AltGr key
    url: https://en.wikipedia.org/wiki/AltGr_key
    publisher: Wikipedia
    accessed: 2026-12-21
  - title: Why Ctrl+Alt shouldn't be used as a shortcut modifier
    url: https://devblogs.microsoft.com/oldnewthing/20040329-00/?p=40003
    publisher: Raymond Chen, Microsoft
    accessed: 2026-12-22
  - title: French (Legacy, AZERTY) keyboard layout
    url: https://kbdlayout.info/kbdfr
    publisher: kbdlayout.info
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

AltGr stands for "Alternate Graphic". Where a US keyboard has a right Alt key,
most European layouts have AltGr. Holding it reaches the third
[shift level](term:shift-level) of each key, and AltGr plus Shift the fourth.
On the French [AZERTY](term:azerty) layout, AltGr+E types `€`.

Each system handles it a little differently:

- **Windows** sends AltGr as Left Ctrl plus Right Alt. AutoHotkey's
  documentation writes it `<^>!` for that reason. Windows also treats Ctrl+Alt
  as AltGr, which is why some Ctrl+Alt shortcuts clash with characters on
  European layouts.
- **Linux** ([XKB](term:xkb)) calls it `ISO_Level3_Shift`. The xkbcommon
  documentation lists level 3 as "AltGr" and level 4 as "Shift + AltGr".
- **macOS** has no AltGr. The Option key plays the same role: it reaches extra
  characters and [dead keys](term:dead-key), such as Option-N for a tilde.

Layouts such as [Ergopti](term:ergopti) and [Bépo](term:bepo) put many symbols
and accents behind AltGr, so it works as a
[symbol layer](term:symbol-layer) that every system already knows.

::demo{name="altgr-layer-demo"}
