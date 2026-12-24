---
type: term
slug: ukelele
locale: en
title: Ukelele
term: Ukelele
aliases: [Ukelele keyboard layout editor, Unicode Keyboard Layout Editor]
category: operating-systems
summary: Ukelele is a free macOS program from SIL that creates and edits keyboard layouts by letting you drag characters onto a drawing of the keys.
description: What the Ukelele keyboard layout editor for macOS does and how it relates to .keylayout files.
related_terms: [keylayout-file, msklc, dead-key, keyboard-layout, klc-file]
sources:
  - title: Ukelele
    url: https://software.sil.org/ukelele/
    publisher: SIL Global
    accessed: 2026-12-21
  - title: 'Technical Note TN2056: Installable Keyboard Layouts'
    url: https://developer.apple.com/library/archive/technotes/tn2056/_index.html
    publisher: Apple Developer
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The name is a play on "Unicode Keyboard Layout Editor". John Brownie wrote it,
and SIL Global distributes it. SIL provides it under a freeware license and
says future versions will be open source. Version 3.7.2, dated 1 December
2026, needs macOS 12 or later.

Ukelele edits [.keylayout files](term:keylayout-file), the XML format Apple
describes in TN2056. Writing that XML by hand is slow: each key needs a
numeric virtual key code, and [dead keys](term:dead-key) are a small state
machine of actions and states. Ukelele hides this: you drag and drop
characters onto keys instead of editing the XML. The result is installed like
any `.keylayout` file, in the `Keyboard Layouts` folder of a Library folder.

It plays the same role on macOS as [MSKLC](term:msklc) on Windows. Like
MSKLC, it only changes what keys type; [tap-hold](term:tap-hold) keys and
[hotstrings](term:hotstring) need a separate program such as
[Hammerspoon](term:hammerspoon) or
[Karabiner-Elements](term:karabiner-elements).
