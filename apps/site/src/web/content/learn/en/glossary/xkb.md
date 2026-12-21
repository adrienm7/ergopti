---
type: term
slug: xkb
locale: en
title: XKB
term: XKB
aliases: [X Keyboard Extension, xkeyboard-config, libxkbcommon]
category: operating-systems
demo: layout-format-viewer
summary: XKB, the X Keyboard Extension, is the system that Linux and other Unix-like desktops use to describe keyboard layouts and turn key presses into symbols.
description: What XKB is, how its keymap is built from rules, models, layouts, variants and options, and where Ergopti's XKB files come from.
related_terms: [keysym, keycode, keymap, compose-key, shift-level, klc-file]
sources:
  - title: The XKB Configuration Guide
    url: https://xorg.freedesktop.org/archive/current/doc/xorg-docs/input/XKB-Config.html
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: Software/XKeyboardConfig
    url: https://wiki.freedesktop.org/Software/XKeyboardConfig/
    publisher: freedesktop.org
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

XKB started as an extension of the X Window System. Its text format is also
read by the libxkbcommon library. On Linux, the chain is: the kernel reports
an evdev [keycode](term:keycode); XKB adds 8 to get its own keycode; the
[keymap](term:keymap) turns it into a [keysym](term:keysym), which a program
turns into text.

A keymap has four parts: `xkb_keycodes`, `xkb_types` (how modifiers choose a
[shift level](term:shift-level)), `xkb_compat` (what modifiers and special
keys do) and `xkb_symbols` (the keysyms of each key). Users rarely write a
full keymap. They pick five settings, which X.Org's guide calls the rules, the
model, the layout, the variant and the options. On X11 you can set them at
runtime with `setxkbmap`, for example `setxkbmap -layout us`.

The layouts themselves live in xkeyboard-config, which freedesktop.org
describes as the shared keyboard configuration database for X, so that
distributions do not each keep their own copy.

The Ergopti generator converts its macOS
[.keylayout file](term:keylayout-file) into XKB symbols and types files, plus
an XCompose file for [Compose](term:compose-key)-style sequences. The Ergoptia
app's Linux installer then puts them in place. See the
[Ergopti installation page](page:ergopti-installation).
