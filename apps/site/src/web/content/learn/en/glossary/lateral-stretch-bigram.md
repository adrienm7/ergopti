---
type: term
slug: lateral-stretch-bigram
locale: en
title: 'Lateral stretch bigram'
term: 'Lateral stretch bigram'
aliases: ['LSB', 'lateral stretch', 'stretch', 'extension']
category: metrics
demo: lateral-stretch-visualiser
summary: 'A lateral stretch bigram is a pair of keys on one hand that forces two neighbouring fingers apart sideways. The hand may also shift to go from one key to the other.'
description: 'What a lateral stretch bigram (LSB) is, why definitions differ between tools, and how Ergopti counts it.'
related_terms: [scissor, finger-load, same-finger-bigram, bigram, row-jump]
sources:
  - title: 'Chapter 7: Lateral stretches'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%207%3A%20Lateral%20Stretches%20(10%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Lateral stretches usually involve the inner column that the index finger
reaches sideways (QWERTY T, G, B and Y, H, N) or the outer keys of the pinky.

Examples on QWERTY with standard fingering: `te` in "ten" (T on the inner
column, then E under the middle finger) and `hi` in "this" (H by the right
index, I by the right middle).

Definitions vary, and the Keyboard Layouts Doc says a stretch depends on hand
size, wrist angle and keyboard type:

- The Keyboard Layouts Doc proposes adjacent fingers 2 key units apart or more,
  and some ring–index pairs 3.5 units apart or more.
- genkey counts any adjacent-finger bigram with a sideways distance of 2 units
  or more, pinky–ring included.
- The Ergo-L glossary counts a same-hand bigram with an "extension", a key off
  the finger's resting column or more than one key away.

Ergopti's `lsb` counts bigrams on one hand, by adjacent fingers, where one key
is lateral: the index's inner column or the pinky's outer keys.

::demo{name="lateral-stretch-visualiser"}
