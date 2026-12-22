---
type: term
slug: key-remapping
locale: en
title: Key remapping
term: Key remapping
aliases: [remapping, rebinding, key rebinding, keymapping]
category: input
summary: Key remapping is changing what a physical key does, for example making Caps Lock act as Ctrl, in the keyboard's firmware, the operating system or a background program.
description: What key remapping is, the three places it can happen (firmware, OS layout, software), and the trade-offs of each.
related_terms: [keyboard-layout, keymap, tap-hold, keyboard-firmware, autohotkey, kanata]
sources:
  - title: Remapping Keys (Keyboard, Mouse and Controller)
    url: https://www.autohotkey.com/docs/v2/misc/Remap.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Keymap Overview
    url: https://docs.qmk.fm/keymap
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Every key press travels from the keyboard to the application in steps, and
each step can change its meaning. Remapping can happen at three levels:

| Where                   | Examples                                                                                                      | Works on      |
| ----------------------- | ------------------------------------------------------------------------------------------------------------- | ------------- |
| Keyboard firmware       | [QMK](term:qmk), [ZMK](term:zmk)                                                                              | any computer  |
| Operating-system layout | [KLC](term:klc-file), `.keylayout`, [XKB](term:xkb)                                                           | that computer |
| Background program      | [AutoHotkey](term:autohotkey), [kanata](term:kanata), [Karabiner-Elements](term:karabiner-elements), Ergoptia | that computer |

A [keyboard layout](term:keyboard-layout) is itself a remapping: the same
physical key gives `q` on QWERTY and `a` on AZERTY. Programs go further, with
[tap-hold](term:tap-hold) keys, [layers](term:layer) and macros that no layout
file can describe.

AutoHotkey shows the simplest form: a script line `a::b` makes A behave like
B. Its own documentation warns that this remapping is "generally not as pure
and effective" as remapping through the Windows registry, because a program
works on events after the system has read them.

Firmware travels with the keyboard but needs a programmable board. Software
works on any keyboard but must run on each computer. [Ergoptia](page:ergoptia) remaps in software on Windows (AutoHotkey),
Linux (evdev) and macOS (a Karabiner runtime it ships), on top of whatever
layout you have installed.
