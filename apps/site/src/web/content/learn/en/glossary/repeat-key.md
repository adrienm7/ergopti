---
type: term
slug: repeat-key
locale: en
title: Repeat key
term: Repeat key
aliases: [QK_REPEAT_KEY, QK_REP, key repeat, letter repeater]
category: input
demo: repeat-key-demo
summary: A repeat key is a key that types the last character or key again. A double letter, such as the zz in dazzle, then needs no second press of the same finger.
description: What a repeat key is, why it removes same-finger double letters, and how QMK, ZMK, kanata and Ergopti provide it.
related_terms: [magic-key, same-key-repeat, same-finger-bigram, keyboard-firmware, hotstring]
sources:
  - title: Repeat Key
    url: https://docs.qmk.fm/features/repeat_key
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Key Repeat Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/key-repeat
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Typing a double letter means pressing the same key twice with the same finger,
a [same-key repeat](term:same-key-repeat). A repeat key turns that into two
different fingers: you type the letter, then press the repeat key with
another finger, often a thumb.

QMK's documentation puts it this way: in "dazzle", a double tap on Z "can
instead be a roll from Z to Repeat, which is potentially faster and more
comfortable". QMK's Repeat Key also remembers the modifiers, so it can repeat a
shortcut such as Ctrl+Shift+Right Arrow. Its companion, the Alternate Repeat
Key, does the "opposite" of the last key (Left after Right) and can be set up
to type anything after a given key, which is the basis of the
[magic key](term:magic-key). ZMK has `&key_repeat` and
[kanata](term:kanata) has a repeat action too.

On the [Ergopti](page:ergopti) layout, the ★ key does this job in software
through [Ergoptia](page:ergoptia-hotstrings): when no abbreviation is waiting
to expand, ★ doubles the previous letter. Ergoptia can also emulate a layout's
own repeat key on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}, since no native layout file
(KLC, `.keylayout`, XKB) can describe one.

The trade-off: a repeat key needs a free, easy key, usually on the thumbs, and
a new habit.

::demo{name="repeat-key-demo"}
