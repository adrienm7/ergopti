---
type: term
slug: layout-optimizer
locale: en
title: 'Layout optimizer'
term: 'Layout optimizer'
aliases: ['layout optimizer', 'layout generator', 'keyboard layout optimizer']
category: metrics
summary: 'A layout optimizer is a program that searches many key arrangements and keeps the one that scores best under a chosen model.'
description: 'What a keyboard layout optimizer does, the search methods it uses, and its limits.'
related_terms: [layout-analyzer, simulated-annealing, weighted-score, effort-model]
sources:
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Simulated annealing'
    url: https://mk.bcgsc.ca/carpalx/?simulated_annealing
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

There are far too many arrangements to try them all: Carpalx notes that 26
letters on 26 keys already give about 4 × 10²⁶ layouts. So optimizers use
search heuristics. They usually start from a random or existing layout, swap
keys, and keep changes that improve a [weighted score](term:weighted-score).

Examples:

- Oxeylyzer's `generate` and `improve` commands, with pins to keep chosen keys
  in place.
- genkey's `generate` and `improve` commands.
- The Keyboard Layout Optimizer, with
  [simulated annealing](term:simulated-annealing) and a genetic algorithm. Its
  README recommends annealing from scratch and the genetic algorithm to stay
  close to an existing layout.
- Carpalx, which uses simulated annealing.

An optimizer is only as good as its model. Weights express preferences, so two
optimizers can produce very different "best" layouts.

Ergopti's optimizer, in [Ergopti Lab](page:lab-optimise), scores every trial
with the analyzer and swaps keys with their Shift level as one unit. Its
default search is late-acceptance hill climbing; simulated annealing, hill
climbing, a genetic algorithm and tabu search are options.

[What is keyboard layout optimization?](article:what-is-keyboard-layout-optimization)
explains the whole method, from the text to the search.
