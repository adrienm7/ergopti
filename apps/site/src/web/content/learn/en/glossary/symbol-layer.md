---
type: term
slug: symbol-layer
locale: en
title: Symbol layer
term: Symbol layer
aliases: [sym layer, symbols layer, punctuation layer]
category: input
demo: altgr-layer-demo
summary: A symbol layer is a layer that puts brackets, operators and other punctuation on the main keys, so you can type them without reaching for the number row.
description: What a symbol layer is, how AltGr already gives one, and how firmware users build their own.
related_terms: [layer, altgr, shift-level, number-layer, base-layer]
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: French (Legacy, AZERTY) keyboard layout
    url: https://kbdlayout.info/kbdfr
    publisher: kbdlayout.info
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

Programmers and writers type many symbols: `{ } [ ] ( ) < > = + - * / \ | & @ #`.
On a standard layout most sit on the number row or behind Shift at the edges.
A symbol layer moves them to the letter keys while a key is held.

There are two common ways to get one:

- **The AltGr level.** Every major system already has a third
  [shift level](term:shift-level) behind [AltGr](term:altgr) (Option on a Mac).
  A [keyboard layout](term:keyboard-layout) can fill it with symbols, and it
  then works everywhere without extra software. French
  [AZERTY](term:azerty) does this on the number row (AltGr+à gives `@`), and
  [Ergopti](term:ergopti) and [Bépo](term:bepo) put many symbols there.
- **A firmware layer.** On [QMK](term:qmk) or [ZMK](term:zmk) you define a
  [layer](term:layer) reached with a thumb key and place each symbol where you
  like. This gives full freedom but lives only on that keyboard.

A good symbol layer groups pairs, such as `(` next to `)`, and puts the most
frequent symbols on the strongest fingers. What is "frequent" depends on what
you write: code, prose or math.

[Symbols for programmers](article:symbol-layers-for-programmers) compares how Arensito, the
French AFNOR standard and Ergopti placed theirs.

::demo{name="altgr-layer-demo"}
