---
type: term
slug: outward-roll
locale: en
title: 'Outward roll'
term: 'Outward roll'
aliases: ['outroll', 'out-roll', 'roll out', 'roulement extérieur']
category: metrics
demo: roll-visualiser
summary: 'An outward roll is a roll whose keys move from the index finger toward the pinky of the same hand.'
description: 'What an outward roll is, with QWERTY examples, and how it compares with an inward roll.'
related_terms: [roll, inward-roll, three-key-roll, redirect]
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
last_reviewed: 2026-12-21
---

"Outward" means toward the pinky, the edge of the keyboard. On QWERTY, `fd`
(index then middle) and `ds` are outward rolls on the left hand; `jk` and `kl`
are outward on the right.

Outward rolls are still rolls: two different fingers of one hand in one
direction. Many typists rate them a little below
[inward rolls](term:inward-roll), and Carpalx's effort model calls outward
rolling such as `ui` undesirable. Oxeylyzer, on the other hand, counts both
directions among the fastest patterns. Treat the difference as a preference.

The Ergo-L glossary defines the outward roll ("roulement extérieur") as two or
more keys on one hand from the index toward the pinky. genkey and Oxeylyzer
count it on [trigrams](term:trigram), two keys on one hand and one on the
other.

In Ergopti's analyzer, `roll_out` is the share of key [bigrams](term:bigram)
on one hand, by different fingers, moving to a lower finger order (toward the
pinky). Like `roll_in`, a higher value is better, but each has its own weight.

::demo{name="roll-visualiser"}
