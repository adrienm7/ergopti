---
type: term
slug: same-finger-bigram
locale: en
title: 'Same-finger bigram'
term: 'Same-finger bigram'
aliases: ['SFB', 'same finger bigram', 'SFU']
category: metrics
demo: sfb-highlighter
summary: 'A same-finger bigram is a pair of consecutive keys, two different keys, that the same finger must press one after the other.'
description: 'What a same-finger bigram (SFB) is, why layouts try to avoid it, and how Ergopti counts it.'
related_terms: [same-finger-skipgram, same-finger-travel, same-key-repeat, bigram, finger-load]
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
last_reviewed: 2026-12-21
---

The finger has to lift off one key and travel to the next before it can press
again, so the two presses cannot overlap. That makes same-finger bigrams slow
and, at speed, a common source of errors. Most [layout analyzers](term:layout-analyzer)
treat them as the first thing to keep low.

Here are two examples with standard touch-typing fingering. On QWERTY and
AZERTY, `ed` is typed by the left middle finger twice: E, then D below it. On
QWERTY, `my` is typed by the right index: M on the bottom row, Y on the top row.
The Keyboard Layouts Doc notes that an SFB across two rows, like `my`, is worse
than one between neighboring keys.

Pressing the same key twice, as in `ll`, is a [same-key repeat](term:same-key-repeat),
not an SFB: the finger does not move. The Ergo-L glossary calls that a
same-key bigram (SKB) and calls the SFB rate of a text its SFU.

In Ergopti's analyzer, an SFB is two consecutive keys on one finger, different
keys, as a share of the key [bigrams](term:bigram) without the space. Two keys of one thumb
count too. Its cost is graded by the rows the finger crosses, and its
[travel](term:same-finger-travel) is priced apart. Ergoptia also offers
[hotstrings](term:hotstring) meant to avoid some of them.

[How to avoid same-finger bigrams](article:how-to-avoid-same-finger-bigrams) shows the
most frequent ones and what moving two letters changes.

::demo{name="sfb-highlighter"}
