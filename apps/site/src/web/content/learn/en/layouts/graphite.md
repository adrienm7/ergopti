---
type: layout
slug: graphite
locale: en
title: 'Graphite: origin, idea, strengths and weaknesses'
layout: Graphite
made_for: [en]
summary: Graphite is an English keyboard layout published by rdavison in 2023. A program placed the letters, then its author tuned the punctuation by hand. It aims for smooth typing on ordinary keyboards without breaking shortcuts on symbols.
description: Where the Graphite keyboard layout comes from, how a program and a person shaped it, what it does well, and what it costs.
related_terms: [redirect, roll, layout-analyzer, alternation]
related: [article:generated-or-hand-made-layouts, article:reading-a-layout-readme-critically]
sources:
  - title: Graphite README
    url: https://github.com/rdavison/graphite-layout
    publisher: rdavison/graphite-layout
    accessed: 2026-12-21
  - title: Graphite commit history
    url: https://github.com/rdavison/graphite-layout/commits/main
    publisher: rdavison/graphite-layout
    accessed: 2026-12-21
  - title: Sturdy
    url: https://o-x-e-y.github.io/layouts/sturdy/index.html
    publisher: Oxey
    accessed: 2026-12-21
measured: graphite
last_reviewed: 2026-12-23
---

## Where it comes from

Graphite was published on GitHub in April 2023 by rdavison, who had typed on
[Dvorak](term:dvorak) for 15 years.

The starting point is Sturdy, a layout produced by a program called Oxeylyzer.
rdavison changed the program to rule out some awkward letter pairs, then ran it
again. Months of daily use followed. Almost every letter moved by hand went back
to where the program had put it.

## The idea

The author wanted hands that take turns often, and also many [rolls](term:roll),
where one hand types letters in a flow. There should be few
[redirects](term:redirect), which are changes of direction within one hand.

`N` rests under the left little finger and `H` under the right index finger. In
English, `N` often comes before a consonant and `H` before a vowel, so both
start many rolls. `S`, which ends many words, is under the left index finger.

The program did not consider Shift, so the punctuation was placed by hand, for
prose and for code.

## What it does well

- The author measured about 3% redirects with Oxeylyzer. The text used is not
  named.
- Each symbol keeps the Shift state it has on QWERTY. Shortcuts that use a
  symbol keep working.
- The page publishes the results of several tools and lists the layout's own
  defects, with ways around them.

## What it costs

- `PH`, `BR` and `MB` are awkward, and fixing one makes another worse, its
  author explains.
- `SC`, `SW` and `GS` fall on one finger. Its author suggests using the middle
  finger for one of the letters.
- The punctuation takes some learning: `<` and `>` trade places, and `-` and `_`
  move. Its author calls it "a bit wacky at first".
- The modified program and its settings are not published on the page, so the
  search cannot be repeated from it.
