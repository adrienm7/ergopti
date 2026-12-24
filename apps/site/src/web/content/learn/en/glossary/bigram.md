---
type: term
slug: bigram
locale: en
title: 'Bigram'
term: 'Bigram'
aliases: ['digram', '2-gram', 'bigramme']
category: metrics
demo: ngram-counter
summary: 'A bigram is a sequence of two consecutive characters or keys in a text.'
description: 'What a bigram is, how bigram counts feed keyboard layout metrics, with examples.'
related_terms: [n-gram, trigram, same-finger-bigram, corpus, character-frequency]
sources:
  - title: 'n-gram'
    url: https://en.wikipedia.org/wiki/N-gram
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Chapter 3: English data'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%203%3A%20English%20Data%20(5%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

"The" contains two bigrams, th and he. The Keyboard Layouts Doc lists th, he,
in, an and ou among the most common bigrams of its English corpus; the exact
order depends on the [corpus](term:corpus).

Layout analyzers look at bigrams because most comfort problems happen between
two presses: the same finger twice
([same-finger bigram](term:same-finger-bigram)), a
[scissor](term:scissor), a [lateral stretch](term:lateral-stretch-bigram) or a
two-key [roll](term:roll). The Ergo-L glossary defines a bigram simply as a
sequence of two keys.

There are two kinds of bigram. A character bigram is two letters of the text.
A key bigram is two presses. They differ when one character needs more than
one press, for example a dead key then a letter for "ê" on some layouts.

Ergopti's analyzer measures key bigrams rebuilt from the character counts. Most
of its bigram metrics are shares of the key bigrams without the space, because
the thumb on the space bar does not collide with the fingers.

::demo{name="ngram-counter"}
