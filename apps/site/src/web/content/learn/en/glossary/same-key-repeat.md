---
type: term
slug: same-key-repeat
locale: en
title: 'Same-key repeat'
term: 'Same-key repeat'
aliases: ['repeat', 'SKB', 'same-key bigram', 'double letter']
category: metrics
demo: repeat-key-demo
summary: 'A same-key repeat is a pair of consecutive presses of the same key, as when typing a double letter.'
description: 'What a same-key repeat is, why it is not a same-finger bigram, and how repeat keys handle it.'
related_terms: [same-finger-bigram, bigram, repeat-key, magic-key]
sources:
  - title: 'Glossaire'
    url: https://ergol.org/ressources/glossaire/
    publisher: 'Ergo-L'
    accessed: 2026-12-21
  - title: 'Chapter 4: SFBs, SFSs and distance'
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/book/Chapter%204%3A%20SFBs%2C%20SFSs%20and%20Distance%20(18%20min).md
    publisher: 'Keyboard Layouts Doc (Markdown port of Ec0vid’s document)'
    accessed: 2026-12-21
  - title: 'Genkey Docs'
    url: https://semilin.github.io/genkey/docs.html
    publisher: 'semilin'
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Double letters, like `ll` in "hello" or `ee` in "see", are same-key repeats.
The finger stays on its key and presses it again, so there is no travel.
That is why analyzers keep repeats apart from
[same-finger bigrams](term:same-finger-bigram), which need a move.

The Ergo-L glossary calls this a same-key bigram (SKB) and its rate in a text
the SKU. It notes that the rate depends mostly on the text, not on the layout,
though dead keys can raise it. genkey adds a small "key travel" value so that
double letters, with zero distance, still count for something in its finger
speed.

In Ergopti's analyzer, `repeat` is the share of key [bigrams](term:bigram)
that press the same key twice. It is shown but carries no weight in the score.
Some layouts and keyboard firmware add a [repeat key](term:repeat-key) or a
[magic key](term:magic-key) on another finger, so a double letter is typed by
two fingers instead of one.

::demo{name="repeat-key-demo"}
