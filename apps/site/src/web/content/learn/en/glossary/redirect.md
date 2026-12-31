---
type: term
slug: redirect
locale: en
title: 'Redirect'
term: 'Redirect'
aliases: ['redirection', 'redir', 'direction change']
category: metrics
demo: roll-visualiser
summary: 'A redirect is a trigram typed with one hand in which the fingers change direction, moving inward and then outward or the reverse.'
description: 'What a redirect is in keyboard layout analysis, with QWERTY examples, and how tools count it.'
related_terms: [bad-redirect, roll, three-key-roll, alternation, trigram]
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

In a redirect the hand has to reverse its motion in the middle of a short
sequence, which many typists find awkward. All the sources below give the
same basic definition.

Examples on QWERTY with standard fingering: `sad` (S ring, A pinky, D middle)
goes outward and then inward, the Keyboard Layouts Doc's example. genkey uses
`sfd`: `sf` is inward and `fd` outward. Oxeylyzer lists `ads`, `pul` and `era`.
The Ergo-L glossary gives `d s f` and `k j l` on AZERTY or QWERTY.

The Keyboard Layouts Doc says whether redirects should be minimized is
partly personal. A redirect that does not use the index finger is often judged
worse; see [bad redirect](term:bad-redirect).

In Ergopti's analyzer, `redirect` is the share of key [trigrams](term:trigram)
without the space typed by one hand, with no finger repeated on two
consecutive keys, whose direction changes. A lower value is better. If the
fingers keep one direction, the trigram is a
[three-key roll](term:three-key-roll) instead.

The kind that uses no index finger has a story of its own, told in [Redirects and bad
redirects](article:redirects-and-bad-redirects-sturdy).

::demo{name="roll-visualiser"}
