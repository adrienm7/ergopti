---
type: term
slug: keysym
locale: en
title: Keysym
term: Keysym
aliases: [key symbol, xkb_keysym_t]
category: operating-systems
demo: keycode-inspector
summary: A keysym, short for key symbol, is the number that XKB on Linux and other Unix-like systems uses for what a key produces. It stands for the symbol or function in the current keyboard state.
description: What an XKB keysym is, how it differs from a keycode, and how a Linux keyboard layout maps keys to keysyms.
related_terms: [keycode, xkb, scancode, shift-level, dead-key, compose-key]
sources:
  - title: Keysyms
    url: https://xkbcommon.org/doc/current/group__keysyms.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

On Linux, the [keycode](term:keycode) says which key was pressed. The keysym
says what it means now. The same key can give several keysyms: libxkbcommon's
example is the key labelled A, which gives `a`, or `A` with Shift. A keysym can
also stand for a function, such as `Left` for an arrow key, or for a
[dead key](term:dead-key).

In an [XKB](term:xkb) keymap, the `xkb_symbols` section is the translation of
key names into keysyms, one per [shift level](term:shift-level). The
`xkb_types` section says which modifiers select which level.

Keysyms are 32-bit numbers with names. Named ones come from the
`xkbcommon-keysyms.h` header, without its `XKB_KEY_` prefix (so `XKB_KEY_a`
is written `a`). Characters without a name can be written as `U` plus their
hexadecimal code point. Programs turn a keysym into text with
functions such as `xkb_keysym_to_utf32()`.

Windows and macOS have no keysym step: their layouts map a
[virtual-key code](term:virtual-key-code) or a macOS virtual key code straight
to characters. The Ergopti generator writes keysyms when it converts the
layout into XKB files for Linux.
