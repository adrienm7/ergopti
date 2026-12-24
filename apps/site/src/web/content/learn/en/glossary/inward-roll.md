---
type: term
slug: inward-roll
locale: en
title: 'Inward roll'
term: 'Inward roll'
aliases: ['inroll', 'in-roll', 'roll in', 'roulement intérieur']
category: metrics
demo: roll-visualiser
summary: 'An inward roll is a roll whose keys move from the outer fingers toward the index finger of the same hand.'
description: 'What an inward roll is, with QWERTY examples, and how Ergopti and other tools define the direction.'
related_terms: [roll, outward-roll, three-key-roll, redirect]
sources:
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

"Inward" means toward the index finger, the center of the keyboard. Pinky to
ring, ring to middle or middle to index are inward moves. On QWERTY, `df`
(middle then index) and `sd` are inward rolls on the left hand; `lk` and `kj`
are inward on the right.

Many analyzers and layout designers prefer inward rolls. Carpalx's typing
effort model says most typists find `iu` (inward) faster and more comfortable
than `it`, and outward rolls such as `ui` less desirable. The Ergo-L glossary
calls the inward roll the most comfortable sequence there is. This is a widely
shared preference, not a measured law, and the Keyboard Layouts Doc says only that
some people take roll direction into account.

Oxeylyzer and genkey count inward rolls on [trigrams](term:trigram): two keys of
one hand moving toward the index, plus one key of the other hand.

In Ergopti's analyzer, each finger has an order from the pinky (0) to the
index (3); moving to a higher order is inward. `roll_in` is the share of key
[bigrams](term:bigram) on one hand, by different fingers, moving inward. Thumb
keys count as the order after the index.

::demo{name="roll-visualiser"}
