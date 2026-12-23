---
type: term
slug: three-key-roll
locale: en
title: 'Three-key roll'
term: 'Three-key roll'
aliases: ['3roll', 'onehand', 'one-hand roll', 'trigram roll']
category: metrics
demo: roll-visualiser
summary: 'A three-key roll is a trigram typed by three different fingers of one hand, moving in the same direction on both steps.'
description: 'What a three-key roll (3roll or onehand) is, with QWERTY examples, and how tools count it.'
related_terms: [roll, inward-roll, outward-roll, redirect, trigram]
sources:
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A three-key roll extends a [roll](term:roll) to three keys on one hand. The
fingers move in one direction the whole time, like a wave. On QWERTY, `wer`
(ring, middle, index) and `sdf` are inward three-key rolls on the left hand;
`fds` is outward.

Names differ. The Keyboard Layouts Doc calls them "3rolls" and says they are
also called "onehands". genkey calls them "onehand rolls" and Oxeylyzer
"onehands"; both count them as desired. If the direction changes in the
middle, the trigram is a [redirect](term:redirect) instead.

The doc notes that layouts with more rolling usually also have more redirects,
and that no layout can maximize every [trigram](term:trigram) statistic at
once.

In Ergopti's analyzer, `roll3_in` counts one-hand trigrams with no repeated
finger whose finger order rises on both moves (toward the index), and
`roll3_out` those that fall on both moves (toward the pinky). Both are shares
of the key trigrams without the space, and a higher value is better.

::demo{name="roll-visualiser"}
