---
type: term
slug: keyboard-firmware
locale: en
title: Keyboard firmware
term: Keyboard firmware
aliases: [firmware, keyboard controller software]
category: hardware
summary: Keyboard firmware is the small program inside a keyboard's own chip that notices which keys are pressed and sends their codes to the computer.
description: What keyboard firmware does, why it sends key codes and not letters, and what open firmware such as QMK and ZMK adds.
related_terms: [qmk, zmk, scancode, keymap, layer, tap-hold]
sources:
  - title: Glossary of QMK Terms
    url: https://docs.qmk.fm/reference_glossary
    publisher: QMK Firmware
    accessed: 2026-12-22
  - title: Understanding QMK's Code
    url: https://docs.qmk.fm/understanding_qmk
    publisher: QMK Firmware
    accessed: 2026-12-22
  - title: How Keys Are Registered, and Interpreted by Computers
    url: https://docs.qmk.fm/how_keyboards_work
    publisher: QMK Firmware
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Every keyboard has one. QMK's glossary puts it simply: firmware is "the
software that controls your MCU", the microcontroller in the keyboard.

Its main job is scanning the matrix. The keys are wired in rows and columns,
and the firmware checks them again and again, in a loop that never ends. When
a key changes from up to down, it looks the position up in its
[keymap](term:keymap) and sends a code over USB or Bluetooth.

That code is a number, not a letter. QMK's documentation explains that the
keyboard sends HID [scancodes](term:scancode), and the operating system's
[keyboard layout](term:keyboard-layout) decides which character appears. So
a keyboard set to send the code for Q will type A on a computer set to
[AZERTY](term:azerty).

Most keyboards ship with fixed firmware. Open firmware such as
[QMK](term:qmk) and [ZMK](term:zmk) lets you rewrite the keymap and add
[layers](term:layer), [tap-hold](term:tap-hold) keys or
[combos](term:combo). These changes live in the keyboard, so they work on any
computer without extra software. On a laptop or a keyboard you cannot reflash,
software such as [kanata](term:kanata) or the [Ergoptia](page:ergoptia) app
gives similar features instead.
