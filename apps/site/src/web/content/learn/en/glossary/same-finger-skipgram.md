---
type: term
slug: same-finger-skipgram
locale: en
title: 'Same-finger skipgram'
term: 'Same-finger skipgram'
aliases: ['SFS', 'same finger skipgram', 'DSFB']
category: metrics
demo: sfs-highlighter
summary: 'A same-finger skipgram is a sequence of three keys in which the first and the third key are different keys pressed by the same finger.'
description: 'What a same-finger skipgram (SFS) is, how it differs from an SFB, and how analyzers weigh it.'
related_terms: [same-finger-bigram, skipgram, trigram, same-finger-travel]
sources:
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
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
last_reviewed: 2026-12-21
---

A same-finger skipgram is a milder cousin of the [same-finger bigram](term:same-finger-bigram).
Another finger presses a key in between, so the first finger has a little time
to move. It still has to travel, and at speed that time is short.

Example: on QWERTY, `may` has an SFS, because M and Y are both typed by the
right index finger with A between them (the Keyboard Layouts Doc's example).
The Ergo-L glossary gives `e a d` and `b u t` on AZERTY or QWERTY. When the
first and third keys are the same key (`e r e`), the finger does not move; the
Ergo-L glossary calls that a same-key skipgram (SKS).

Tools weigh skipgrams differently. Oxeylyzer calls them dSFBs and counts
weaker versions with up to three keys in between. genkey divides the distance
by the length of the gap in its finger speed metric.

In Ergopti's analyzer, `sfs` is the share of key [trigrams](term:trigram) without the space
whose first and third keys are different keys on one finger. Half of their
travel also counts in [same-finger travel](term:same-finger-travel).

::demo{name="sfs-highlighter"}
