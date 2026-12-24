---
type: term
slug: character-frequency
locale: en
title: 'Character frequency'
term: 'Character frequency'
aliases: ['letter frequency', 'unigram frequency', 'monogram frequency']
category: metrics
demo: ngram-counter
summary: 'Character frequency is how often each letter, digit or symbol appears in a text, usually given as a share of all characters.'
description: 'What character frequency is, why it varies by language and text, and how layouts use it.'
related_terms: [corpus, n-gram, bigram, finger-load, home-row-usage]
sources:
  - title: 'English Letter Frequency Counts: Mayzner Revisited'
    url: https://norvig.com/mayzner.html
    publisher: 'Peter Norvig'
    accessed: 2026-12-21
  - title: 'Letter frequency'
    url: https://en.wikipedia.org/wiki/Letter_frequency
    publisher: 'Wikipedia'
    accessed: 2026-12-21
  - title: 'Chapter 3: English data'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%203%3A%20English%20Data%20(5%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Colemak Mod-DH'
    url: https://colemakmods.github.io/mod-dh/
    publisher: 'ColemakMods'
    accessed: 2026-12-21
  - title: 'Oxeylyzer README'
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: 'Oxeylyzer'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Character frequency is the first thing a layout designer looks at: the most
common letters should go on the easiest keys. The Colemak Mod-DH project, for
example, assigns the ten most common English letters to the ten easiest keys.

For English, Peter Norvig's count over the Google Books data gives the order
"ETAOIN SRHLDCU", with E first. The Keyboard Layouts Doc's English corpus puts
E, T, O, A, I and N on top, and the doc notes that results vary with the
corpus. So frequencies are always "on this text", never universal.

Other languages differ. Oxeylyzer's documentation notes that é occurs about
2.3% of the time in French, more than some letters of the basic alphabet, so
it may deserve its own key. On Ergopti's French Wikipedia corpus, the most frequent letters are
{{data:examples.top_letters.fr_wikipedia_1m}}.

Frequency alone does not make a layout: which letters follow each other, the
[bigrams](term:bigram), decides same-finger bigrams and rolls.

[The most used keys on a keyboard](article:most-used-keys-on-a-keyboard) counts presses
instead of letters, with the space bar and Shift.

::demo{name="ngram-counter"}
