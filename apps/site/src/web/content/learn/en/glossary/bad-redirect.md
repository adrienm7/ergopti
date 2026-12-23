---
type: term
slug: bad-redirect
locale: en
title: 'Bad redirect'
term: 'Bad redirect'
aliases: ['weak redirect', 'mauvaise redirection', 'redirect without index']
category: metrics
demo: roll-visualiser
summary: 'A bad redirect is a redirect, a one-hand trigram that changes direction, in which none of the three keys is pressed by the index finger.'
description: 'What a bad (weak) redirect is, why the index finger matters, and how tools count it.'
related_terms: [redirect, pinky-ring-bigram, three-key-roll, trigram]
sources:
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
  - title: 'Analyseur'
    url: https://ergol.org/stats/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
  - title: 'Keyboard layout playground'
    url: https://cyanophage.github.io/playground.html
    publisher: 'Cyanophage'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The index finger is the most agile finger and often anchors a direction change.
Without it, the pinky, ring and middle fingers must reverse among themselves,
which many people find hard. The Keyboard Layouts Doc says these are
sometimes called "weak" or "bad" redirects, and adds that typists with good
finger independence, for example from playing an instrument, may not mind
them.

Example on QWERTY: `sad` and `ads` use the left ring, pinky and middle fingers,
so they are bad redirects. `era` uses the index (R), so it is a plain
[redirect](term:redirect).

The definition is the same in the tools that count it: Oxeylyzer calls a bad
redirect one where none of the keys use the index, Cyanophage's playground a
redirect where none of the fingers is the index, and the Ergo-L glossary a
redirect without the index, "one of the worst sequences" on a keyboard. The
Ergo-L analyzer lists the bad-redirect rate among its five main criteria.

In Ergopti's analyzer, `redirect_bad` counts redirects without the index; each
is counted in `redirect` too, and both lower the score.

::demo{name="roll-visualiser"}
