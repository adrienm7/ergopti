---
type: layout
slug: halmak
locale: en
title: 'Halmak: origin, idea, strengths and weaknesses'
layout: Halmak
made_for: [en]
summary: Halmak is an English keyboard layout generated in 2016 by a program of Nikolay Nemshilov. The program kept the layouts that typed the most text for a fixed amount of effort. The current version is Halmak 2.2.
description: Where the Halmak layout comes from, how a program found it, what it does well, what it costs, and the figures its author published.
related_terms: [layout-optimizer, effort-model, corpus, same-finger-bigram]
related:
  [
    article:generated-or-hand-made-layouts,
    article:sfb-versus-effort,
    article:what-is-keyboard-layout-optimization
  ]
sources:
  - title: Halmak
    url: https://github.com/MadRabbit/halmak
    publisher: GitHub
    accessed: 2026-12-21
  - title: Keyboard genetics
    url: https://github.com/MadRabbit/keyboard-genetics
    publisher: GitHub
    accessed: 2026-12-21
  - title: 'keyboard-genetics: src/runner.js'
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/runner.js
    publisher: GitHub
    accessed: 2026-12-21
  - title: Type RTC
    url: https://raw.githubusercontent.com/kaievns/keyboard-analytics/master/README.md
    publisher: GitHub
    accessed: 2026-12-21
  - title: Comparison of layouts
    url: https://colemakmods.github.io/mod-dh/compare.html
    publisher: Colemak Mod-DH
    accessed: 2026-12-21
  - title: In Search of the Ultimate Keyboard Layout
    url: https://jwulf.github.io/blog/2019/11/ultimate-keyboard
    publisher: Josh Wulf
    accessed: 2026-12-21
measured: halmak
last_reviewed: 2026-12-23
---

## Where it comes from

Nikolay Nemshilov generated Halmak in 2016 with a program written for this
purpose. The current version is Halmak 2.2, and the author describes the program
as "officially finished".

The name mixes HAL 9000, for artificial intelligence, and Dvorak, as thanks for
August Dvorak's work.

## The idea

The goal was to find "the most efficient keyboard layout" with a method inspired
by evolution. The program creates layouts, keeps those with good results,
changes them a little, and starts again.

Each key has a cost, taken from hand movements that the author followed on
video. The program types a text and counts how far it gets with a fixed amount
of effort. Using the same finger for two different keys in a row costs much
more.

In the result, the frequent consonants `S`, `H`, `N` and `T` rest under the left
hand. The vowels `A`, `E`, `O` and `I` rest under the right. The comma and the
period take the middle of this row.

## What it does well

- In its author's simulation, it is 134% more efficient than QWERTY, on articles
  from online media.
- Punctuation fills part of the center columns. Josh Wulf, who used it, says
  this removes sideways finger movements.
- The program is public, so anyone can read how a layout earns its score.

## What it costs

- Two letters in a row often fall on the same finger: 2.96% on English books,
  against 1.67% for Colemak. Both figures come from the Colemak-DH project's
  tool.
- The score does not look at how three or more keys follow each other.
- The articles used were never published, because of copyright. Nobody can
  repeat the figures exactly.
- `C` and `V` are swapped, and `X` and `Z` move. Wulf had to adapt the layout to
  get consistent shortcuts.
