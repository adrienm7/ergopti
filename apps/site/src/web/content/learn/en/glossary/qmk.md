---
type: term
slug: qmk
locale: en
title: QMK
term: QMK
aliases: [QMK Firmware, Quantum Mechanical Keyboard Firmware]
category: hardware
summary: QMK, the Quantum Mechanical Keyboard Firmware, is open-source firmware that runs inside many custom keyboards and lets you program each key, layer and tap-hold behaviour.
description: What QMK firmware is, how its keymaps and keycodes work, and what it can and cannot change.
related_terms: [keyboard-firmware, zmk, keymap, keycode, layer, mod-tap]
sources:
  - title: QMK Firmware
    url: https://docs.qmk.fm/
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Glossary of QMK Terms
    url: https://docs.qmk.fm/reference_glossary
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Understanding QMK's Code
    url: https://docs.qmk.fm/understanding_qmk
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Split Keyboard
    url: https://docs.qmk.fm/features/split_keyboard
    publisher: QMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

QMK describes itself as "an open source community centered around developing
computer input devices". In practice it is the [firmware](term:keyboard-firmware)
behind many hobby and ergonomic keyboards.

A QMK [keymap](term:keymap) is written in C. It is an array with one
[keycode](term:keycode) per key position and one table per
[layer](term:layer). QMK's glossary defines a keycode as a 2-byte number:
basic keycodes such as `KC_A` match the USB HID codes, and higher values are
"quantum" keycodes for QMK's own features, such as [mod-tap](term:mod-tap)
keys, [one-shot keys](term:one-shot-key) or [combos](term:combo). The code
runs on many chips; QMK's own guide names AVR chips like the atmega32u4 as the
most common platform, with ChibiOS for others. It also supports
[split keyboards](term:split-keyboard), with one controller in each half.

What QMK cannot do is choose characters. It sends key codes, and the
computer's [keyboard layout](term:keyboard-layout) still turns them into
letters. People who use a layout such as [Ergopti](term:ergopti) on a QMK
board usually keep the layout installed in the system and use QMK for
layers and thumb keys. [ZMK](term:zmk) is the main alternative for wireless
keyboards.
