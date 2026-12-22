---
type: term
slug: magic-key
locale: en
title: Magic key
term: Magic key
aliases: [adaptive key, alternate repeat key, context key, ★ key]
category: input
demo: magic-key-demo
summary: A magic key is a key whose output depends on what you typed just before it, so one press can finish a frequent or awkward sequence of letters.
description: What a magic key is, where the idea comes from (QMK's Alternate Repeat Key, Magic Sturdy), and how Ergopti's ★ key uses it.
related_terms: [repeat-key, same-finger-bigram, hotstring, trigger-character, keyboard-layout]
sources:
  - title: Repeat Key
    url: https://docs.qmk.fm/features/repeat_key
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Keyboard Layouts (README)
    url: https://raw.githubusercontent.com/Ikcelaks/keyboard_layouts/main/README.md
    publisher: Ikcelaks on GitHub
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

A normal key always types the same thing. A magic key reads the previous
character first, then chooses. After `r` it might type `l`; after `c` it
might type `y`. The rules are picked so that the magic key replaces a second
key that would be awkward, often a [same-finger bigram](term:same-finger-bigram).

The idea grew from QMK's Repeat Key feature. Its Alternate Repeat Key performs
an "alternate" of the last key, and the QMK documentation shows how to use it
to eliminate same-finger bigrams and even to type whole words. The layout
author Ikcelaks calls such a key the "magic" key in the Magic Sturdy layout,
built on that Alternate Repeat Key: in Magic Sturdy the key types `L` after
`R`, and `Y` after `C`, `P`, `D`, `G` or `W`. A plain
[repeat key](term:repeat-key) is the simplest magic key: its only rule is "type
the last character again".

[Ergopti](page:ergopti)'s ★ key works in software through
[Ergoptia](page:ergoptia-hotstrings), on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}. It ends an
abbreviation (`ty★` gives "thank you"), doubles the previous letter when no
abbreviation matches, and on Ergopti replaces `j`: `,a` gives "ja". Its
character is configurable. Ergoptia can also emulate a layout's own magic key,
with rules of the form "after this text, type that".

The cost: what a key types now depends on context, which takes time to learn
and is hard to show on a printed layout.

::demo{name="magic-key-demo"}
