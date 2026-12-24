---
type: term
slug: pinky-load
locale: en
title: 'Pinky load'
term: 'Pinky load'
aliases: ['pinky usage', 'little finger load']
category: metrics
demo: finger-load-heatmap
summary: 'Pinky load is the share of keystrokes that both little fingers type for a given layout and text.'
description: 'What pinky load is, why layouts try to keep it low, and how Ergopti measures it.'
related_terms: [finger-load, finger-imbalance, pinky-ring-bigram, home-row-usage]
sources:
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Analyseur'
    url: https://ergol.org/stats/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The pinky is the shortest and usually the weakest finger. On a standard
keyboard it also covers the most keys: on QWERTY the left pinky has Q, A, Z
and the keys around them, and the right pinky P, the semicolon, the slash and
most of the punctuation keys to their right, plus Enter, Backspace and Shift.

Many tools try to keep it low. Carpalx lists limited use of weak fingers among
the agreed properties of a good layout. Oxeylyzer's "max finger use" exists to
cap columns that look good on paper but put too much on one finger, like a
heavy pinky column. The Ergo-L analyzer asks for a finger load that spares the
pinkies.

Pinky load counts key presses only. How awkward the pinky's work is shows in
other metrics, such as [pinky–ring bigrams](term:pinky-ring-bigram) and
[same-finger bigrams](term:same-finger-bigram) on the pinky.

In Ergopti's analyzer, `pinky_load` is both pinkies' share of the non-thumb
presses. A separate metric, `outer_column`, counts presses on the farthest
right-hand column.

::demo{name="finger-load-heatmap"}
