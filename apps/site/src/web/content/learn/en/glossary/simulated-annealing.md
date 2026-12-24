---
type: term
slug: simulated-annealing
locale: en
title: 'Simulated annealing'
term: 'Simulated annealing'
aliases: ['SA', 'annealing']
category: metrics
summary: 'Simulated annealing is a search method that sometimes accepts a worse solution, less and less often over time, so it can escape local optima while looking for a minimum.'
description: 'What simulated annealing is, where it comes from, and how keyboard layout optimizers use it.'
related_terms: [layout-optimizer, weighted-score, layout-analyzer, effort-model]
sources:
  - title: 'Optimization by Simulated Annealing (Kirkpatrick, Gelatt and Vecchi, Science 220(4598):671–680, 1983), Crossref record of DOI 10.1126/science.220.4598.671'
    url: https://api.crossref.org/works/10.1126/science.220.4598.671
    publisher: 'Crossref'
    accessed: 2026-12-21
  - title: 'Simulated annealing'
    url: https://en.wikipedia.org/wiki/Simulated_annealing
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Simulated annealing'
    url: https://mk.bcgsc.ca/carpalx/?simulated_annealing
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The name comes from annealing in metallurgy: a metal cooled slowly settles into
a low-energy state. Kirkpatrick, Gelatt and Vecchi described the method for
optimization in Science in 1983, drawing an analogy with statistical
mechanics.

For keyboards, the steps are simple. Start from a layout, swap two keys, and
compute the change in score. A better layout is always kept. A worse one is
kept with a probability that depends on how much worse it is and on a
"temperature". The temperature starts high, so many bad swaps pass, and falls
step by step, so the search settles. Accepting some bad moves lets it leave a
layout that no single swap can improve.

Carpalx uses simulated annealing to search for layouts. The Keyboard Layout
Optimizer offers it too, and its README says it produces the best layouts from
scratch.

In Ergopti's [optimizer](term:layout-optimizer), annealing is one of five
methods, not the default. It measures the mean worsening of 24 random swaps to
set a starting temperature that accepts such a swap half of the time, then
cools it geometrically to a thousandth of that.
