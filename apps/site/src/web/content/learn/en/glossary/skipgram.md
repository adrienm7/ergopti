---
type: term
slug: skipgram
locale: en
title: 'Skipgram'
term: 'Skipgram'
aliases: ['skip-gram', 'skip-1-gram', 'skip bigram']
category: metrics
summary: 'A skipgram is a pair of characters or keys separated by one or more other characters, such as the first and third letters of a trigram.'
description: 'What a skipgram is in layout analysis, how skip-1-grams are counted, and a note on Ergopti’s own use of the word.'
related_terms: [same-finger-skipgram, trigram, bigram, n-gram, row-jump]
sources:
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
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

In "the", t and e form a skip-1-gram: one letter, h, sits between them. A
skip-2-gram has two letters between, and so on.

Skipgrams matter because a finger used again soon has little time to move. The
Keyboard Layouts Doc describes two aspects: the distance and the number of
keys between. In "thought" on QWERTY, `t_g` is a skip-3-gram on the left
index, barely noticeable, while `h_u` is a skip-1-gram.

Tools use skipgrams in different ways. genkey's finger speed divides each
distance by the length of the gap, so a wider gap counts less. Oxeylyzer's
finger speed includes skipgrams with up to three characters in between.

The most common skipgram metric is the
[same-finger skipgram](term:same-finger-skipgram). Some tools also count
lateral stretch or scissor skipgrams.

A note on names: in Ergopti's analyzer, the maintainer's word « skipgram »
means something else, a pair of keys on two different fingers of one hand on
different rows. That metric is called [row jump](term:row-jump) here to avoid
confusion.
