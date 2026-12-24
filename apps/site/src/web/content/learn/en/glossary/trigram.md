---
type: term
slug: trigram
locale: en
title: 'Trigram'
term: 'Trigram'
aliases: ['3-gram', 'trigramme']
category: metrics
demo: ngram-counter
summary: 'A trigram is a sequence of three consecutive characters or keys in a text.'
description: 'What a trigram is and how trigram counts give rolls, alternation, redirects and skipgrams.'
related_terms: [n-gram, bigram, skipgram, redirect, alternation]
sources:
  - title: 'n-gram'
    url: https://en.wikipedia.org/wiki/N-gram
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Chapter 8: Trigram stats'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%208%3A%20Trigram%20Stats%20(14%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

"The" is one trigram; "then" holds two, the and hen.

Some patterns only appear over three keys. The Keyboard Layouts Doc explains
that its hand-motion statistics are based on trigrams so that a sequence like
`dfdfdf` is not counted as many rolls when it is really one long one-hand
sequence. Trigrams give:

- [alternation](term:alternation): left, right, left;
- [rolls](term:roll) of two keys plus a hand change, and
  [three-key rolls](term:three-key-roll);
- [redirects](term:redirect) and [bad redirects](term:bad-redirect);
- [same-finger skipgrams](term:same-finger-skipgram), from the first and third
  keys.

There are far more distinct trigrams than bigrams. genkey's documentation says
trigram calculations slow generation a lot, so it can use only the most common
ones.

Ergopti's analyzer counts character trigrams up to line breaks and tabs, then
rebuilds key trigrams from them. It sorts them into inward and outward
three-key rolls, alternation, redirects, mixed rolls and same-finger
trigrams.

::demo{name="ngram-counter"}
