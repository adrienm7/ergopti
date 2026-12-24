---
type: term
slug: iso-keyboard
locale: en
title: ISO keyboard
term: ISO keyboard
aliases: [ISO layout, ISO 105-key keyboard, European keyboard]
category: hardware
demo: keyboard-geometry-switcher
summary: An ISO keyboard is the physical key arrangement common in Europe, with a tall Enter key spanning two rows and an extra key between the left Shift and Z.
description: How an ISO keyboard differs from ANSI and JIS boards, which standard describes it, and why layouts ship ISO and ANSI versions.
related_terms: [ansi-keyboard, jis-keyboard, row-stagger, azerty, keylayout-file, virtual-key-code]
sources:
  - title: ISO/IEC 9995
    url: https://en.wikipedia.org/wiki/ISO/IEC_9995
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Keyboard layout
    url: https://en.wikipedia.org/wiki/Keyboard_layout
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: HID Usage Tables 1.5
    url: https://www.usb.org/sites/default/files/hut1_5.pdf
    publisher: USB Implementers Forum
    accessed: 2026-12-22
  - title: Virtual-Key Codes (Winuser.h)
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes
    publisher: Microsoft Learn
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

"ISO" here means the shape of the board, not the letters on it. French
[AZERTY](term:azerty), German [QWERTZ](term:qwertz) and UK keyboards are all
usually ISO boards.

You can recognize one by two details:

- **The Enter key** is tall: it covers two rows, so its outline looks like an
  upside-down L.
- **The left Shift** is short, because there is one more key between it and
  Z (or W on AZERTY). On French AZERTY that key gives `<` and `>`.

The ISO/IEC 9995 series of standards describes keyboards for text and office
systems. Its grid names each position by row and column; that extra key is
B00, which the US layout uses to make its left Shift wider instead. Computers
know about the key too: USB calls it "Keyboard Non-US \ and |", typically near
the left Shift, and Windows gives it the
[virtual-key code](term:virtual-key-code) `VK_OEM_102`.

One extra key matters for layout design. A layout built for ISO can use it for
a letter or a symbol, and an [ANSI keyboard](term:ansi-keyboard) has no such
key. This is why Ergopti ships separate ISO and ANSI
[.keylayout files](term:keylayout-file) for macOS. See the
[Ergopti installation page](page:ergopti-installation).
