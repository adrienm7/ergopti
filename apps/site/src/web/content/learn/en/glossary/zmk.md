---
type: term
slug: zmk
locale: en
title: ZMK
term: ZMK
aliases: [ZMK Firmware]
category: hardware
summary: ZMK is open-source keyboard firmware built on the Zephyr real-time operating system, designed for wired and especially wireless Bluetooth keyboards.
description: What ZMK firmware is, how its keymaps and behaviours work, and how it handles wireless split keyboards.
related_terms: [keyboard-firmware, qmk, keymap, split-keyboard, mod-tap, layer]
sources:
  - title: Introduction to ZMK
    url: https://zmk.dev/docs
    publisher: ZMK Firmware
    accessed: 2026-12-22
  - title: Keymaps & Behaviors
    url: https://zmk.dev/docs/keymaps
    publisher: ZMK Firmware
    accessed: 2026-12-22
  - title: Split Keyboards
    url: https://zmk.dev/docs/features/split-keyboards
    publisher: ZMK Firmware
    accessed: 2026-12-22
  - title: Kinesis Advantage360 Split Ergonomic Keyboard
    url: https://kinesis-ergo.com/keyboards/advantage360/
    publisher: Kinesis
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

ZMK's documentation calls it "an open source (MIT) keyboard firmware built on
the Zephyr Project Real Time Operating System". Its strength is
Bluetooth Low Energy: its feature list includes low latency and pairing with
several devices.

A ZMK [keymap](term:keymap) is a devicetree file named `<keyboard>.keymap`.
Each [layer](term:layer) is a list of bindings, one per key. A binding calls a
"behaviour": `&kp A` presses A, and `&mt LSHIFT D` is a
[mod-tap](term:mod-tap) key that types D when tapped and acts as Shift when
held.

For a [split keyboard](term:split-keyboard), one half is the "central" and
the others are "peripherals". The peripherals send key positions to the
central, which runs the keymap and talks to the computer. By convention the
left half is the central. The ZMK docs note that wireless splits are
supported while wired split support was still in development when this page
was reviewed.

Like [QMK](term:qmk), ZMK sends key codes; the computer's
[keyboard layout](term:keyboard-layout) still decides which letters appear.
Some commercial keyboards offer it as an option, such as the Kinesis
Advantage360 Professional.
