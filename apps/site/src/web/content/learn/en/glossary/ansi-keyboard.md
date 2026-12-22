---
type: term
slug: ansi-keyboard
locale: en
title: ANSI keyboard
term: ANSI keyboard
aliases: [ANSI layout, US keyboard, ANSI 104-key keyboard]
category: hardware
demo: keyboard-geometry-switcher
summary: An ANSI keyboard is the physical key arrangement common in the United States, with a wide left Shift key and a one-row Enter key.
description: How an ANSI keyboard differs from an ISO keyboard, which standard it follows, and what that means for keyboard layouts.
related_terms: [iso-keyboard, jis-keyboard, qwerty, row-stagger, keylayout-file]
sources:
  - title: Keyboard layout
    url: https://en.wikipedia.org/wiki/Keyboard_layout
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: ISO/IEC 9995
    url: https://en.wikipedia.org/wiki/ISO/IEC_9995
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Computer keyboard
    url: https://en.wikipedia.org/wiki/Computer_keyboard
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Virtual-Key Codes (Winuser.h)
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes
    publisher: Microsoft Learn
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

ANSI is the American National Standards Institute. The US standard behind
this shape is usually given as ANSI-INCITS 154-1988, and a full-size US board
typically has 104 keys, one fewer than the usual 105-key ISO board.

Compared with an [ISO keyboard](term:iso-keyboard), the differences are easy
to see:

- **The left Shift is wide.** There is no extra key between Shift and Z. In
  the ISO/IEC 9995 grid, the US layout uses that spot, B00, to lengthen Shift.
- **The Enter key is one row high**, wide and flat rather than tall.

Most keys are the same, and both boards share the same
[row stagger](term:row-stagger). Microsoft's list of
[virtual-key codes](term:virtual-key-code) often describes punctuation keys
"for the US ANSI keyboard", because their meaning varies on other boards.

For a layout designer, one fewer key means one fewer place for a letter or
symbol. A layout made for ISO, such as [AZERTY](term:azerty) or
[Ergopti](term:ergopti), needs an ANSI version that moves the character of the
missing key somewhere else. Ergopti ships its own ANSI
[.keylayout file](term:keylayout-file) for macOS for this reason; see the
[Ergopti installation page](page:ergopti-installation).
