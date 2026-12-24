---
type: term
slug: hand-balance
locale: en
title: 'Hand balance'
term: 'Hand balance'
aliases: ['hand imbalance', 'hand disbalance', 'left-right balance']
category: metrics
demo: finger-load-heatmap
summary: 'Hand balance is the split of keystrokes between the left hand and the right hand for a given layout and text.'
description: 'What hand balance means in layout analysis, why it is debated, and how Ergopti measures it.'
related_terms: [finger-load, finger-imbalance, alternation, same-hand-run]
sources:
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

If one hand types far more than the other, it does more of the work. On
QWERTY, many frequent English letters, such as E, A, S, T and R, are on the
left hand.

Whether perfect balance is the goal is debated. Carpalx lists "balanced
hand-use vs right-hand priority" among the open questions of a typing model.
The Keyboard Layout Optimizer has a "hand disbalance" metric that asks whether
the left and right hands are similarly loaded.

Balance is not the same as [alternation](term:alternation). A layout can split
the presses 50/50 and still type long one-hand stretches; see
[same-hand run](term:same-hand-run).

In Ergopti's analyzer, `hand_imbalance` is the gap between the left and right
hands' shares of the non-thumb presses, in percentage points; lower is better.
The thumbs are left out because the space bar would otherwise dominate.

::demo{name="finger-load-heatmap"}
