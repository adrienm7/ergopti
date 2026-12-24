---
type: term
slug: roll
locale: en
title: 'Roll'
term: 'Roll'
aliases: ['finger roll', 'rolling', '2roll', 'bigram roll']
category: metrics
demo: roll-visualiser
summary: 'A roll is a sequence of keys pressed by different fingers of the same hand, moving in one direction across the hand.'
description: 'What a roll is in keyboard layout analysis, inward and outward rolls, and how tools define them.'
related_terms: [inward-roll, outward-roll, three-key-roll, alternation, redirect]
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
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Many typists find rolls fast and comfortable, because the next finger can get
ready while the first one presses. Drumming your fingers on a table is a roll.
On QWERTY, `as` and `df` are rolls on the left hand.

Tools do not all count rolls the same way:

- The Keyboard Layouts Doc, genkey and Oxeylyzer count a roll on
  [trigrams](term:trigram): two keys on one hand, by different fingers, then a
  key on the other hand, or the reverse. QWERTY `our` is the doc's example.
- The Ergo-L glossary calls two or more keys chained on one hand a roll
  ("roulement").
- Ergopti's analyzer counts two-key rolls on [bigrams](term:bigram): one hand,
  different fingers. Three keys in one direction are a
  [three-key roll](term:three-key-roll).

Direction matters to many people. A roll toward the index is an
[inward roll](term:inward-roll); one toward the pinky is an
[outward roll](term:outward-roll). The Keyboard Layouts Doc also warns that a
roll can still include an uncomfortable [scissor](term:scissor) or
[lateral stretch](term:lateral-stretch-bigram).

::demo{name="roll-visualiser"}
