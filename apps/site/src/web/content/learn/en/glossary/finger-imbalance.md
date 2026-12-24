---
type: term
slug: finger-imbalance
locale: en
title: 'Finger imbalance'
term: 'Finger imbalance'
aliases: ['finger balance', 'finger disbalance', 'index balance']
category: metrics
demo: finger-load-heatmap
summary: 'Finger imbalance is a measure of how far a layout’s share of keystrokes per finger is from a chosen ideal load.'
description: 'What finger imbalance measures, how the ideal load is chosen, and how Ergopti and other tools compute it.'
related_terms: [finger-load, pinky-load, hand-balance, weighted-score]
sources:
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

[Finger load](term:finger-load) gives eight shares. Finger imbalance turns them
into one number by comparing them with a target. The target is a choice, not a
fact: most people agree the index should do more than the pinky, but not on
exact shares.

Tools pick different targets. The Keyboard Layout Optimizer's "finger balance"
compares each finger with an intended load, pinkies less than index fingers.
genkey only checks the two index fingers: its "index balance" is the gap
between left and right index usage.

In Ergopti's analyzer, `finger_imbalance` is half the sum, over the eight
fingers, of the gap between each finger's share of the non-thumb presses and
the ideal load. Halving it means a value reads as the share of presses that
would have to move to another finger. The ideal load can be edited in Ergopti
Lab; it must keep, on each hand, index at least middle, middle at least ring,
and ring at least pinky. The keys of the fingers above their target carry the
cost on the heatmap.

::demo{name="finger-load-heatmap"}
