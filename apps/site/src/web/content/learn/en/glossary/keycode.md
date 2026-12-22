---
type: term
slug: keycode
locale: en
title: Keycode
term: Keycode
aliases: [key code]
category: operating-systems
demo: keycode-inspector
summary: A keycode is the number that a program or operating system uses to name a key after reading its scancode, before any layout turns it into a character.
description: What a keycode is on Linux, XKB, macOS and QMK, and how it sits between the scancode and the typed character.
related_terms: [scancode, virtual-key-code, keysym, xkb, qmk]
sources:
  - title: Input event codes
    url: https://www.kernel.org/doc/html/latest/input/event-codes.html
    publisher: The Linux Kernel documentation
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: 'Technical Note TN2056: Installable Keyboard Layouts'
    url: https://developer.apple.com/library/archive/technotes/tn2056/_index.html
    publisher: Apple Developer
    accessed: 2026-12-21
  - title: Glossary of QMK Terms
    url: https://docs.qmk.fm/reference_glossary
    publisher: QMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

"Keycode" is a common word with a slightly different meaning on each system.
In every case it sits in the middle of the chain
[scancode](term:scancode) → keycode → layout → character.

- **Linux.** The kernel's input layer reports key events as `KEY_<name>`
  codes, such as `KEY_A`, with value 1 on press and 0 on release. Programs read
  them through evdev, the kernel's generic event interface.
- **XKB.** An [XKB](term:xkb) keymap names keys in its `xkb_keycodes`
  section. libxkbcommon notes that these usually are the evdev codes plus a
  constant offset of 8, kept for historical reasons.
- **macOS.** A [.keylayout file](term:keylayout-file) maps "virtual key codes"
  to output. Apple's TN2056 gives code 0 as the key that types `a` on a US
  layout.
- **Windows.** The equivalent is the
  [virtual-key code](term:virtual-key-code).
- **Keyboard firmware.** In [QMK](term:qmk), a keycode is a 2-byte number in
  the keymap, such as `KC_A`; basic keycodes match HID usages.

A keycode still does not say which letter is typed. Only the active
[keyboard layout](term:keyboard-layout), with the state of Shift and other
[modifier keys](term:modifier-key), decides that.
