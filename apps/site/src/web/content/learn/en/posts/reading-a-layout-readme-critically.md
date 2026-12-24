---
type: post
slug: reading-a-layout-readme-critically
locale: en
title: Reading a keyboard layout README critically
summary: Layout pages are full of numbers, but many cannot be checked. A number you can trust names its tool and version, its corpus, and what exactly it counts. Colemak, Halmak, Focal and Graphite show the range, from claims with no corpus to per-pair lists anyone can test. A four-question checklist helps.
description: Which published keyboard layout numbers can be reproduced, which cannot, and a checklist (tool, version, corpus, definition) for any layout README.
related_terms:
  - layout-analyzer
  - corpus
  - same-finger-bigram
  - weighted-score
  - effort-model
related:
  - post:corpora-decide-layouts
  - post:how-we-measure-sfb
  - post:testing-a-layout-analyzer
  - article:how-to-choose-a-keyboard-layout
keywords:
  - keyboard layout statistics explained
  - are keyboard layout claims true
  - halmak 134 percent
  - how to compare keyboard layout stats
  - keyboard layout readme
pages:
  - lab-compare
  - ergopti-benchmarks
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: '## 17. Reading a layout README critically'
sources:
  - title: Colemak home page
    url: https://colemak.com/
    publisher: Shai Coleman (colemak.com)
    accessed: 2026-12-21
  - title: Colemak, Ergonomic
    url: https://colemak.com/Ergonomic
    publisher: Shai Coleman (colemak.com)
    accessed: 2026-12-21
  - title: Halmak README
    url: https://raw.githubusercontent.com/kaievns/halmak/master/README.md
    publisher: Nikolay Nemshilov (kaievns/halmak)
    accessed: 2026-12-21
  - title: Keyboard Genetics README
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/README.md
    publisher: Nikolay Nemshilov (kaievns/keyboard-genetics)
    accessed: 2026-12-21
  - title: keyboard-genetics src/stats.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-22
  - title: Focal README
    url: https://raw.githubusercontent.com/Keyhabit/Focal-keyboard-layout/main/README.md
    publisher: Keyhabit
    accessed: 2026-12-22
  - title: Focal comparison sheet (image, copied in a pull-request fork)
    url: https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/ULC-Ultimate-Layout-Comparison-xlsx--Excel-13072024-223126.jpg
    publisher: Keyhabit (copied by Roang-zero1)
    accessed: 2026-12-22
  - title: Focal versus Gallium comparison (image, copied in a pull-request fork)
    url: https://raw.githubusercontent.com/Roang-zero1/Focal-keyboard-layout/main/images/HNM-ZYFCW-comparison-xlsx--Excel-13072024-220440.jpg
    publisher: Keyhabit (copied by Roang-zero1)
    accessed: 2026-12-22
  - title: Graphite README
    url: https://raw.githubusercontent.com/rdavison/graphite-layout/main/README.md
    publisher: rdavison/graphite-layout
    accessed: 2026-12-21
  - title: Canary README
    url: https://raw.githubusercontent.com/Apsu/Canary/main/README.md
    publisher: Apsu/Canary (AKL community)
    accessed: 2026-12-21
  - title: 200 WPM - Final Reflection on Semimak
    url: https://www.semilin.dev/blog/final-reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: Layout analysis engine
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Every alternative layout comes with a page of numbers: fewer same-finger
pairs, more rolls, less finger travel. Some of those numbers you can check on
your own computer. Others cannot be checked at all, because the page does not
say how they were made. This post looks at four real READMEs, from the vaguest
to the most useful, and ends with a short checklist you can use on any layout.

## What makes a number checkable

A layout number is the output of a recipe. To repeat it, you need every
ingredient:

- **the tool**, and the exact version or commit, because tools change their
  rules over time;
- **the corpus**, as a file you can download, because the text changes the
  result (see [corpora decide layouts](post:corpora-decide-layouts));
- **the definition**, because two tools can use the same word for different
  counts (see [how we measure SFB](post:how-we-measure-sfb));
- **the exact layout and fingering**, because one swapped key or a different
  finger on the bottom row changes everything.

Miss one, and the number becomes a story rather than a measurement. That does
not make it false. It makes it impossible to verify.

## Colemak: strong claims, no recipe

Colemak, released by Shai Coleman in 2006, is one of the best-known
alternatives to QWERTY. Its site gives striking comparisons. The home page says
your fingers move "2.2x more" on QWERTY than on Colemak, with "16x more same
hand row jumping". These figures come with no tool version and no corpus.

The Ergonomic page gives the same kind of comparison in another form: on
QWERTY "102% more than Colemak", again with no tool and no corpus. A reader who
does the sums finds that 102% more is about 2.02 times, not 2.2. Two pages of
the same site disagree, and neither says which text was used, so neither can
be rechecked.

To be fair, these pages are written for newcomers, and this post does not
question the direction of the claims. The issue is the size of the gap, which
nobody can reproduce from what the pages say.

## Halmak: a precise number with a hidden meaning

Halmak was generated in 2016 by Nikolay Nemshilov's genetic algorithm,
`keyboard-genetics`. Its README lists "efficiency" gains over QWERTY, measured
with that project on the author's private corpus of online articles: Dvorak
`+77%`, Colemak `+84%`, Workman `+101%` and Halmak `+134%`.

The README does not define "efficiency". The code does, in a way. The program
types the text until a fixed effort budget runs out, and ranks layouts by how
far they got. Our reading, not the author's statement: `+134%` would mean
Halmak types about 2.34 times as much text as QWERTY for the same simulated
effort, in that program's own effort model.

Three things make the number hard to use:

1. **The corpus is private.** The project README says the author did not have
   the rights to share the articles.
2. **The model is the author's.** The per-key effort table came from tracking
   the author's own hands.
3. **The score measures one thing.** Rolls, redirects and skipgrams are not in
   it, so the number says nothing about them.

The post on [generated or hand-made layouts](post:generated-or-hand-made-layouts)
looks at the search itself.

## Focal: numbers as pictures

Focal, published in 2024 by Keyhabit, is described in its README as "a
high-performing alternative to Gallium, Sturdy and other custom keyboard
layouts". Almost the whole README is images: the layout, an analyzer
screenshot and three spreadsheet tables. The text adds two short notes.

The tables are honest in one way: each row says where its value came from, as
"[source: Oxey's]" or "[source: Keysolve]". The overall sheet also shows the
designer's category weights, which add up to 100: same-finger bigrams 25%,
skipgrams 10%, "pinkies off home" 20%, inward rolls 10%, the ratio of rolls
to redirects 20%, scissoring 15%, and several categories at 0%, such as
lateral stretches, center columns and total redirects.

That openness about weights is useful. It tells you what the layout was built
to win. But pictures have limits:

- you cannot copy the values, search them or diff them between versions;
- the corpus behind the "Oxey's" rows is not named;
- the final ranking is the designer's own weighted score, and a different set
  of weights would rank differently.

semi, the author of Semimak, put the general point well: if you make an
analyzer optimize a layout for certain metrics, "it's going to do better than
other layouts in those metrics". A self-weighted ranking is a statement of
goals, not a verdict.

## Graphite: a model worth copying

Graphite's README goes much further than most. It prints the full output of
several analyzers side by side, and it lists the layout's remaining same-finger
bigrams one by one, with each pair's share. The top entries are pairs like
`sc`, `ue`, `rl`, `oa` and `ph`.

A per-pair list is the most checkable thing a README can publish:

- you can count those pairs in any text and see whether they matter for you;
- a test can compare each pair, not only a total that hides where it comes from;
- you can see the designer's trade-offs. The README has its own "Shortcomings"
  section, naming `BR`, `PH`, `MB`, `SC`, `SW` and `GS` with workarounds.

Graphite is not perfect either. The README does not name the corpus behind its
Oxeylyzer and genkey figures, and it uses slightly different punctuation in
each analyzer's layout string, which changes their numbers. But a reader can
see all of that, which is the point.

## A quieter trap: which layout was measured?

Even the layout itself can drift. Canary's README names no analyzer and no
corpus for its own figures. The research behind this post also found that one
public layout site stores a Canary definition with two letters swapped compared
with the official one. Anyone reproducing Canary's numbers should take the
layout from its own README.

## A four-question checklist

Before you trust a layout number, ask:

1. **Which tool, and which version?** "Measured with genkey" is not enough if
   genkey has changed its rules since.
2. **Which corpus, and can I download it?** A named, pinned file beats "an
   English corpus".
3. **What exactly is counted?** Are key repeats in the same-finger figure? Is
   the space in the trigrams? What is the total it divides by?
4. **Which layout, on which board and fingering?** Check the letters against
   the designer's own file, and check for an angle mod or a split board.

If a number fails two of these, read it as a hint, not a fact. And never compare
a number from one tool with a number from another: their definitions differ
even when their names match.

## How Ergopti tries to pass its own test

We hold Ergopti to the same standard. The analysis engine behind
[Ergopti Lab](page:lab-compare) is described in a public design document, with
every metric's definition. Its built-in corpora are listed with their source and
license. The numbers on these pages are not typed by hand: they are generated
from the analyzer, so they change when the corpus or the layout changes. The
[benchmarks page](page:ergopti-benchmarks) and the post on
[testing a layout analyzer](post:testing-a-layout-analyzer) explain how the
engine is checked against other tools.

That does not make our numbers comparable with another analyzer's. It makes
them checkable, which is the most any README can honestly promise.
