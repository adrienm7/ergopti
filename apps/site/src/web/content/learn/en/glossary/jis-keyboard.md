---
type: term
slug: jis-keyboard
locale: en
title: JIS keyboard
term: JIS keyboard
aliases: [JIS layout, Japanese keyboard, 106-key keyboard, 109-key keyboard]
category: hardware
summary: A JIS keyboard is the physical key arrangement used in Japan, with a shorter space bar and extra keys for switching between Japanese input modes.
description: How a Japanese JIS keyboard differs from ISO and ANSI boards, and which extra keys it adds.
related_terms: [iso-keyboard, ansi-keyboard, scancode, virtual-key-code, row-stagger]
sources:
  - title: Keyboard layout
    url: https://en.wikipedia.org/wiki/Keyboard_layout
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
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

JIS stands for Japanese Industrial Standards; the keyboard standard is
JIS X 6002-1980. Japanese text mixes kana and kanji, so typing usually goes
through an input method that converts what you type. The board adds keys to
control it.

Compared with an [ANSI](term:ansi-keyboard) or
[ISO keyboard](term:iso-keyboard):

- **The space bar is shorter**, and so is Backspace, to make room for four
  more keys.
- **It is the right Shift that is shorter**, not the left one.
- **Extra keys** sit around the space bar and in other spots. USB defines
  codes for the Katakana, Hiragana and Zenkaku/Hankaku keys of Japanese
  keyboards, and Windows has [virtual-key codes](term:virtual-key-code) for
  "IME convert" and "IME nonconvert". Microsoft's
  [scancode](term:scancode) table marks several "International" keys as
  present on Japanese keyboards.

Like ISO and ANSI, a JIS board keeps the classic
[row stagger](term:row-stagger). For an alternative layout, the extra keys
near the thumbs can be useful: tools such as [kanata](term:kanata) or
[AutoHotkey](term:autohotkey) can remap them to Shift, Backspace or a
[layer](term:layer) key, as long as the system reports a code for them.
