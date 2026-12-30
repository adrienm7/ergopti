---
type: layout
slug: aptv3
locale: en
title: 'APTv3: origin, idea, strengths and weaknesses'
layout: APTv3
made_for: [en]
summary: APT is an English keyboard layout published by Apsu in 2021. Its third version, APTv3, keeps consonants on the left and vowels on the right, and favors inward rolls. A variant adapts it to ordinary keyboards.
description: Where the APTv3 keyboard layout comes from, how Apsu refined it swap by swap, what it does well, and what it costs.
related_terms: [angle-mod, roll, row-stagger, same-finger-bigram]
related: [article:row-stagger-canary-apt-angle-mod]
sources:
  - title: APTv3 Layout README
    url: https://github.com/Apsu/APT
    publisher: Apsu/APT
    accessed: 2026-12-21
  - title: APT commit history
    url: https://github.com/Apsu/APT/commits/main
    publisher: Apsu/APT
    accessed: 2026-12-21
  - title: CTGAP keyboard layouts
    url: https://github.com/CTGAP/ctgap-keyboard-layout
    publisher: CTGAP
    accessed: 2026-12-21
  - title: APT
    url: https://layouts.wiki/layouts/english/2021/apt/
    publisher: Layouts Wiki
    accessed: 2026-12-21
measured: aptv3
last_reviewed: 2026-12-23
---

## Where it comes from

APT is an English layout published on GitHub by Apsu. The visible history starts
in June 2021. The third version, APTv3, dates from the end of that year, and the
last visible change from January 2022.

It starts from two earlier layouts: MTGAP, by Michael Dickens, and CTGAP. The
first version has the same block of vowels as CTGAP 2.0. Then many small swaps,
made one at a time, moved it away from its models.

## The idea

The project page gives no list of goals, but it shows what its author measures.
It looks at [rolls](term:roll), where neighboring fingers of one hand type
letters in a flow. It also looks at two letters in a row typed by the same
finger, and at the balance between the index fingers.

Consonants stay on the left, with `R`, `S`, `T` and `H` at rest. The vowels `E`,
`A` and `I` rest under the right hand. Punctuation left the center columns for
the bottom right row.

On an ordinary keyboard, each row is shifted sideways, which makes the bottom
left keys hard to reach. APTv3 therefore has a variant with an
[Angle Mod](term:angle-mod): five letters slide along that row, and their
fingers move with them.

## What it does well

- Its author measured about 39% inward rolls against 11% outward ones, with the
  genkey tool, on the 500 most frequent groups of three letters.
- In the same measure, the two index fingers share the work almost equally:
  12.2% and 12.3%.
- With the Angle Mod, the letters that share a finger stay the same,
  except for the rare `X`.

## What it costs

- The published figures do not name the text they were measured on, which makes
  them hard to check.
- The authors of CTGAP write that APT no longer resembles their layouts, and
  that they would not use it themselves.
- The page gives no written reason for most letter positions, and never explains
  the name.
- Version numbers differ between places: the Layouts Wiki lists five versions,
  while the project page presents the third.
