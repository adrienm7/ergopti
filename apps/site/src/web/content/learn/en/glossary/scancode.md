---
type: term
slug: scancode
locale: en
title: Scancode
term: Scancode
aliases: [scan code, hardware code, HID usage ID]
category: operating-systems
demo: keycode-inspector
summary: A scancode is the number a keyboard reports for a physical key, which names where the key is and not which letter it will type.
description: What a scancode is, how it differs from a key code and a character, and how Windows, macOS and Linux receive it.
related_terms: [keycode, virtual-key-code, keysym, keyboard-layout, keyboard-firmware]
sources:
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: HID Usage Tables 1.5
    url: https://www.usb.org/sites/default/files/hut1_5.pdf
    publisher: USB Implementers Forum
    accessed: 2026-12-21
  - title: How Keys Are Registered, and Interpreted by Computers
    url: https://docs.qmk.fm/how_keyboards_work
    publisher: QMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A key press travels through several steps before it becomes a letter. The
scancode is the first step. It only says "this key, at this place, went down"
(and later "went up": Microsoft notes that a key sends one code on press and
another on release).

A USB keyboard sends a HID usage ID from the USB HID Usage Tables. The key in
the top-left letter position sends the usage "Keyboard q and Q" whether its cap
says Q, as on [QWERTY](term:qwerty), or A, as on [AZERTY](term:azerty). The
tables say so directly: a German keyboard uses the Y usage for its Z key, and
the host system does the remapping. Windows turns these usages into its own
"Scan 1" codes; for example, the Q position is `0x10`.

The operating system then turns the scancode into a
[keycode](term:keycode) or [virtual-key code](term:virtual-key-code), and the
active [keyboard layout](term:keyboard-layout) decides the character or
[keysym](term:keysym). Because the scancode ignores the layout, games use it
for WASD keys, and a remapping tool can use it to move a key without caring
which layout is active. The Ergoptia app's Windows driver, for example, names
keys such as `SC138` (right Alt) by scancode in its
[AutoHotkey](term:autohotkey) code.
