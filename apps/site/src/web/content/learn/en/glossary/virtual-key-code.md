---
type: term
slug: virtual-key-code
locale: en
title: Virtual-key code
term: Virtual-key code
aliases: [virtual key code, VK code, VK]
category: operating-systems
demo: keycode-inspector
summary: A virtual-key code is the device-independent number Windows gives a key after its keyboard driver reads the scancode, such as 0x41 for the A key.
description: What a Windows virtual-key code is, how it differs from a scancode, and why the VK_OEM codes vary between keyboards.
related_terms: [scancode, keycode, klc-file, autohotkey, keyboard-layout]
sources:
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: Virtual-Key Codes (Winuser.h)
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/virtual-key-codes
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: List of Keys (Keyboard, Mouse and Controller)
    url: https://www.autohotkey.com/docs/v2/KeyList.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Microsoft describes the Windows chain like this. The keyboard sends a
[scancode](term:scancode), a device-dependent value. The system maps it to a
virtual-key code, a device-independent value "that identifies the purpose of a
key". A keystroke message carries both. Later, `TranslateMessage` asks the
[keyboard layout](term:keyboard-layout) for the character, taking Shift and
Caps Lock into account, and the program receives a `WM_CHAR` message.

The layout itself decides the virtual-key code of each position. On an
[AZERTY](term:azerty) layout, the top-left letter key gives `VK_A` (0x41),
while the same physical key gives `VK_Q` (0x51) on [QWERTY](term:qwerty).
Most programs read shortcuts such as Ctrl+Z from the virtual-key code, not
from the position.

Letter and digit keys use the same numbers as the ASCII capitals and digits. Punctuation keys use `VK_OEM_*`
codes, and Microsoft warns that these "can vary by keyboard". `VK_OEM_102`,
for instance, is the extra key next to left Shift on an
[ISO keyboard](term:iso-keyboard).

A [KLC file](term:klc-file) lists, for each scancode, its virtual-key code and
its characters. [AutoHotkey](term:autohotkey) accepts both forms: `VKnn` for a
virtual-key code and `SCnnn` for a scancode.
