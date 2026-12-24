---
type: term
slug: same-hand-run
locale: en
title: 'Same-hand run'
term: 'Same-hand run'
aliases: ['hand run', 'one-hand sequence', 'no handswitch']
category: metrics
summary: 'A same-hand run is a stretch of consecutive keystrokes typed by the same hand before the other hand takes over.'
description: 'What a same-hand run is, why long one-hand stretches matter, and how Ergopti measures them.'
related_terms: [alternation, hand-balance, roll, redirect]
sources:
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Short runs, two or three keys, are what [rolls](term:roll) are made of. Long
runs leave one hand doing all the work while the other waits. On QWERTY,
"were" and "sweater" are typed by the left hand alone, and "minimum" by the
right hand alone.

The Keyboard Layouts Doc describes the trade-off: layouts that roll more have
"higher highs" but "lower lows", with long same-hand sequences, while
[alternation](term:alternation) gives a steadier rhythm. The Keyboard Layout
Optimizer has related metrics, such as how often no hand switch happens within
a [trigram](term:trigram).

Most analyzers only look at bigrams and trigrams, so they cannot see a run of
six keys directly. Ergopti's `hand_run` metric gives each keystroke a
multiplier from the length of the run it is in (1 for a perfect alternation,
then growing with the length) and reports 100 times the mean multiplier minus
one. It is 0 when the hands alternate on every key. The space and the thumb
keys end a run, and the run length is estimated from the key bigrams and
trigrams as a chain.
