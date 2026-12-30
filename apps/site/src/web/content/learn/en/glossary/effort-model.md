---
type: term
slug: effort-model
locale: en
title: 'Effort model'
term: 'Effort model'
aliases: ['typing effort model', 'effort grid', 'key effort', 'key costs']
category: metrics
demo: layout-compare
summary: 'An effort model is a set of rules that gives each key, or each sequence of keys, a cost meant to reflect how hard it is to type.'
description: 'What a typing effort model is, how Carpalx and Colemak Mod-DH build one, and how Ergopti estimates effort.'
related_terms: [weighted-score, travel-distance, layout-analyzer, layout-optimizer]
sources:
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Typing Effort Grid'
    url: https://colemakmods.github.io/mod-dh/model.html
    publisher: 'ColemakMods'
    accessed: 2026-12-21
  - title: 'Keyboard Layout Optimizer README'
    url: https://raw.githubusercontent.com/dariogoetz/keyboard_layout_optimizer/master/README.md
    publisher: 'Dario Götz'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

An [analyzer](term:layout-analyzer) needs some idea of what is hard before it
can compare layouts. Carpalx notes that the result of a layout search depends
on the training text, the effort model and the search algorithm, and that the
model is the most subjective of the three.

Some common designs:

- A key effort grid: one cost per key, from its distance to the home position
  and the finger used. The Colemak Mod-DH project derives its grid from hand
  and keyboard geometry, and says a full analysis also needs bigrams, finger
  balance and rolls.
- Sequence costs: Carpalx scores triads, three-character pieces of the
  text, from finger travel, hand, finger and row penalties, and a "stroke
  path" term for the pattern of finger movement.
- Many separate metrics combined with weights, as in the Keyboard Layout
  Optimizer (key costs, finger repeats, movement patterns and more).

Ergopti's analyzer follows the third design: its effort is the
[weighted score](term:weighted-score) of its metrics, with no single grid. It
also gives each frequent word an effort, the points the score would take off a
text made of that word only.

These designs can disagree about the same layout: [SFB against
effort](article:sfb-versus-effort) shows two that won on one kind of model and lose on the
other.

::demo{name="layout-compare"}
