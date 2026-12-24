---
type: term
slug: n-gram
locale: en
title: 'N-gram'
term: 'N-gram'
aliases: ['ngram', 'n-grams', 'unigram', 'monogram']
category: metrics
demo: ngram-counter
summary: 'An n-gram is a sequence of n consecutive items, such as letters, keys or words, taken from a text.'
description: 'What an n-gram is, how unigrams, bigrams and trigrams are counted, and why layout analyzers use them.'
related_terms: [bigram, trigram, skipgram, corpus, character-frequency]
sources:
  - title: 'n-gram'
    url: https://en.wikipedia.org/wiki/N-gram
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Speech and Language Processing, chapter 3: N-gram Language Models (Jurafsky and Martin, draft)'
    url: https://web.stanford.edu/~jurafsky/slp3/3.pdf
    publisher: 'Stanford University'
    accessed: 2026-12-21
  - title: 'Chapter 3: English data'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%203%3A%20English%20Data%20(5%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The "n" is the length. A 1-gram (unigram) is one character, a 2-gram is a
[bigram](term:bigram) and a 3-gram is a [trigram](term:trigram). In language
technology n-grams are often of words; Jurafsky and Martin's textbook, for
example, calls "the water" a bigram. Layout analysis uses n-grams of
characters, or of the keys that type them.

Take the word "typed": its letter bigrams are ty, yp, pe and ed, and its
trigrams are typ, ype and ped.

Counting n-grams over a [corpus](term:corpus) gives the raw material of most
layout metrics. Unigrams give [finger load](term:finger-load) and row usage.
Bigrams give [same-finger bigrams](term:same-finger-bigram), scissors and
two-key rolls. Trigrams give redirects, alternation and
[skipgrams](term:skipgram).

Ergopti's analyzer counts character n-grams up to three, keeping case and
spaces, and cuts them at line breaks and tabs. It then rebuilds the n-grams of
keys from them, so a dead key followed by a letter adds its
own key pairs.

::demo{name="ngram-counter"}
