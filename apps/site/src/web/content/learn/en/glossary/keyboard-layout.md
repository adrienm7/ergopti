---
type: term
slug: keyboard-layout
locale: en
title: Keyboard layout
term: Keyboard layout
aliases: [layout, key layout, keyboard mapping]
category: layouts
demo: layout-compare
summary: A keyboard layout is the rule that says which character or action each key of a keyboard produces, alone or with modifier keys such as Shift.
description: What a keyboard layout is, how it differs from the physical keyboard, and why the same keys can type QWERTY, AZERTY or another layout.
related_terms: [qwerty, azerty, keymap, shift-level, iso-keyboard, key-remapping]
sources:
  - title: Windows keyboard layouts
    url: https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: French (Legacy, AZERTY) keyboard layout
    url: https://kbdlayout.info/kbdfr
    publisher: kbdlayout.info
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The layout is software, not hardware. The keyboard only sends a code for the
physical key you pressed (a [scancode](term:scancode)). The operating system
then looks up the active layout to decide which character to type. This is why
one keyboard can type [QWERTY](term:qwerty) on one computer and
[AZERTY](term:azerty) on another, even if the printed labels do not change.

A layout usually has several levels. The base level gives lowercase letters;
the [Shift level](term:shift-level) gives capitals; an [AltGr](term:altgr)
level and [dead keys](term:dead-key) give extra symbols and accents.

Microsoft lists more than a hundred layouts shipped with Windows, from Albanian
to Colemak and Dvorak. macOS and Linux also ship many. You can also design your
own, then install it like any other.

Changing the layout does not change the shape of the keyboard: that is the
board's geometry, such as [ISO](term:iso-keyboard) or
[ANSI](term:ansi-keyboard). Changing which physical key does what with an extra
program is called [key remapping](term:key-remapping).
