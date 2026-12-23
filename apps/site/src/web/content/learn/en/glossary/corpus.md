---
type: term
slug: corpus
locale: en
title: 'Corpus'
term: 'Corpus'
aliases: ['text corpus', 'corpora', 'training text']
category: metrics
demo: ngram-counter
summary: 'A corpus is a large collection of real text used to count how often letters and letter sequences occur.'
description: 'What a corpus is in keyboard layout analysis, why the choice of text changes the results, and which corpora Ergopti uses.'
related_terms: [n-gram, character-frequency, bigram, layout-analyser]
sources:
  - title: 'Text corpus'
    url: https://en.wikipedia.org/wiki/Text_corpus
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Speech and Language Processing, chapter 2: Words and Tokens (Jurafsky and Martin, draft)'
    url: https://web.stanford.edu/~jurafsky/slp3/2.pdf
    publisher: 'Stanford University'
    accessed: 2026-12-21
  - title: 'Typing effort model'
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: 'Carpalx, Martin Krzywinski'
    accessed: 2026-12-21
  - title: 'Chapter 3: English data'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%203%3A%20English%20Data%20(5%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

In linguistics a corpus is a dataset of language. A layout
[analyzer](term:layout-analyser) reduces one to counts of characters,
[bigrams](term:bigram) and [trigrams](term:trigram), then asks how a layout
would type them.

The choice matters. Carpalx says the training text decides how well a layout
generalizes: it should look like what the typist really writes. The Keyboard
Layouts Doc shows that letter rankings shift between sources; on typing
websites like TypeRacer or MonkeyType, H is about as common as R. A layout
tuned for English novels may not suit French e-mail or code.

Corpora are also prepared in different ways. Oxeylyzer, for example, has
corpus rules that turn a capital into a simulated Shift press plus its
lower-case letter, and that normalize unusual punctuation.

Ergopti's analyzer ships built-in corpora in several languages (literature,
encyclopedia, news, sentence and word lists, and code), each with its license
in a register. You can also paste your own text, and Ergoptia can pass counts
of your own typing on your computer, without any text leaving it.

::demo{name="ngram-counter"}
