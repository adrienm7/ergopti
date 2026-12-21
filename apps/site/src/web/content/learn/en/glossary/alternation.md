---
type: term
slug: alternation
locale: en
title: 'Alternation'
term: 'Alternation'
aliases: ['hand alternation', 'alternate', 'alt']
category: metrics
demo: roll-visualiser
summary: 'Alternation is a trigram typed by switching hands on every key: one hand, then the other, then the first again.'
description: 'What hand alternation is in layout analysis, how it trades off against rolls, and how tools count it.'
related_terms: [roll, redirect, same-hand-run, hand-balance, trigram]
sources:
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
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

While one hand presses a key, the other can get ready for the next, so
alternation gives a steady rhythm. The Ergo-L glossary notes that the Dvorak
layout favours hand alternation, for historical reasons tied to typewriters. On QWERTY, `and` is an alternation: A (left),
N (right), D (left). Oxeylyzer gives `pen` and `ake` as examples.

The definitions mostly agree. genkey counts trigrams where every key switches
hands. Oxeylyzer counts trigrams whose first and third keys are on one hand and
the middle key on the other, and treats the case where the first and third keys
share a finger as a separate, worse class ("alternates sfs").

The Keyboard Layouts Doc describes a trade-off: layouts with more alternation
tend to have fewer [rolls](term:roll) and fewer [redirects](term:redirect), and
the right balance is a matter of taste.

In Ergopti's analyser, `alternation` is the share of key
[trigrams](term:trigram) whose hand changes on both moves, with no repeated
finger. Whether it earns points at all is a switch of the score settings. The
related [same-hand run](term:same-hand-run) metric looks at longer stretches.

::demo{name="roll-visualiser"}
