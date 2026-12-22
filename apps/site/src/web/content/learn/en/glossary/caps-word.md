---
type: term
slug: caps-word
locale: en
title: Caps Word
term: Caps Word
aliases: [CapsWord, caps-word, CW_TOGG]
category: input
demo: caps-word-demo
summary: Caps Word is a mode that types the next word in capital letters and turns itself off when the word ends, unlike Caps Lock, which stays on.
description: What Caps Word is, what ends it, and how QMK, ZMK, kanata and Ergoptia implement it.
related_terms: [one-shot-key, modifier-key, shift-level, tap-hold, layer]
sources:
  - title: Caps Word
    url: https://docs.qmk.fm/features/caps_word
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Caps Word Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/caps-word
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Caps Lock is easy to leave on by mistake. Caps Word solves that: you turn it
on, type a word such as `NASA` or `MAX_SIZE`, and it turns off by itself at the
end of the word.

In QMK, Caps Word capitalises letters and turns `-` into `_`, which helps when
typing constant names in code. It stops at a space or any key other than
letters, digits, `-`, `_`, Delete or Backspace, and after five seconds of
idle time. You can turn it on with its own key or by pressing both Shift keys
together. ZMK's caps word behaves the same way: it applies Shift to the letters
A to Z and turns off when a key outside its "continue list" is pressed.
[Kanata](term:kanata) has a `caps-word` action too.

QMK notes a limit worth knowing: firmware sees keycodes, not characters, so on
a non-US operating-system layout it may shift the wrong keys. Software that
reads the typed text does not have that problem.

[Ergoptia](page:ergoptia-features) offers CapsWord on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}
as an action you can put on a key or a tap-hold. It ends on a word delimiter of
the hotstring catalogue, after an idle delay, or on a mouse or touchpad click,
each of which you can configure.

::demo{name="caps-word-demo"}
