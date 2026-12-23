---
type: term
slug: weighted-score
locale: en
title: 'Weighted score'
term: 'Weighted score'
aliases: ['global score', 'layout score', 'composite score', 'mark']
category: metrics
demo: layout-compare
summary: 'A weighted score is a single number that sums a layout’s metrics, each multiplied by a weight that says how much it matters.'
description: 'What a weighted layout score is, why its weights are choices, and how Ergopti computes its score and mark.'
related_terms: [layout-analyser, layout-optimiser, effort-model, same-finger-bigram]
sources:
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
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

A score lets you rank layouts and lets an [optimizer](term:layout-optimiser)
compare trials. Penalties such as [same-finger bigrams](term:same-finger-bigram)
count against a layout; rewards such as [rolls](term:roll) count for it.

The weights are opinions, and the sources say so. genkey's documentation calls
its score "a very arbitrary number" that should not be read as a layout's
objective quality. Oxeylyzer lets you edit every weight and save presets. The
Ergo-L analyzer gives no overall score at all, quoting Goodhart's law: when a
measure becomes a target, it ceases to be a good measure.

Ergopti's score adds, for each metric, its weight times its value, with a plus
sign when higher is better and a minus sign when lower is better. A penalty can
have a floor, below which it costs nothing. Some metrics are graded, with a
different factor for each kind of event. Every weight can be changed in
[Ergopti Lab](page:lab-compare). The result is also shown as a mark, an index
where QWERTY on the same text and settings reads 100.

::demo{name="layout-compare"}
