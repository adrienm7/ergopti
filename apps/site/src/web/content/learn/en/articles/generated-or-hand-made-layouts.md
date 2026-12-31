---
type: article
slug: generated-or-hand-made-layouts
locale: en
title: 'Generated or hand-made? Halmak, Graphite and Gallium'
summary: Some layouts are found by a computer search, some are built by hand, and most are a mix. Halmak came from a genetic algorithm, Graphite from an analyzer run plus months of hand-tuned punctuation, and Gallium from hand work on finger columns. The search finds letters well; people still decide what the score cannot see.
description: How much of Halmak, Graphite and Gallium came from an optimizer, where hand work still won, and what Ergopti's Optimizer leaves to the designer.
category: layouts
related_terms:
  - layout-optimizer
  - simulated-annealing
  - layout-analyzer
  - effort-model
  - weighted-score
  - corpus
related:
  - article:what-is-keyboard-layout-optimization
  - article:how-ergopti-scores-a-layout
  - article:column-composition
  - article:reading-a-layout-readme-critically
keywords:
  - computer generated keyboard layout
  - halmak keyboard layout genetic algorithm
  - graphite keyboard layout oxeylyzer
  - gallium keyboard layout
  - can an algorithm design a keyboard layout
pages:
  - lab-optimise
  - lab-compare
sources:
  - title: Halmak README
    url: https://raw.githubusercontent.com/kaievns/halmak/master/README.md
    publisher: Nikolay Nemshilov (kaievns/halmak)
    accessed: 2026-12-22
  - title: Keyboard Genetics README
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/README.md
    publisher: Nikolay Nemshilov (kaievns/keyboard-genetics)
    accessed: 2026-12-21
  - title: keyboard-genetics src/runner.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/runner.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-21
  - title: keyboard-genetics src/stats.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-21
  - title: keyboard-genetics src/population.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/population.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-21
  - title: keyboard-genetics src/genome.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/genome.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-22
  - title: Graphite README
    url: https://raw.githubusercontent.com/rdavison/graphite-layout/main/README.md
    publisher: rdavison/graphite-layout
    accessed: 2026-12-21
  - title: Gallium README
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/README.md
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-22
  - title: Recurva README
    url: https://raw.githubusercontent.com/GalileoBlues/Recurva/main/README.md
    publisher: GalileoBlues/Recurva
    accessed: 2026-12-21
  - title: Layout optimizer (Model, Search, Change penalty, Existing layouts)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/optimizer/docs/layout-optimizer.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Informations sur la disposition Ergopti (genesis, changelog)
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Can a computer design a keyboard layout? Partly. A program can try millions of
letter arrangements and keep the one that scores best. But it only knows the
score it was given. Three English layouts show the range: Halmak was found by a
genetic algorithm, Graphite came from an analyzer and then months of hand
tuning, and Gallium was mostly built by hand. Here is what each method did
well, and where people still had to step in.

## What does a generator actually do? {#what-a-generator-actually-does}

A [layout optimizer](term:layout-optimizer) is a search. It starts from some
arrangement, swaps keys, measures the result on a [corpus](term:corpus) with a
[layout analyzer](term:layout-analyzer), and keeps the swaps that help. The
article on
[keyboard layout optimization](article:what-is-keyboard-layout-optimization)
explains the methods, such as
[simulated annealing](term:simulated-annealing) and genetic algorithms.

The key point is that the search measures nothing on its own. It follows the
score. If the score misses something, the search will happily make it worse.

## How was Halmak found? {#halmak-a-genetic-search-with-a-clear-target}

Halmak is an English layout generated in 2016 by Nikolay Nemshilov with his
`keyboard-genetics` project. The README calls it "an AI designed keyboard
layout". The project README calls itself "an attempt to discover and design the
most efficient keyboard layout by using an evolution algorithm based AI", and
says it "is officially finished".

The code shows what "efficient" means here:

- **The fitness is text typed within a budget.** The runner types the corpus
  character by character, adding each key's effort, until a fixed effort limit
  is reached. The layout's result is how far it got.
- **Same-finger and same-hand pairs cost extra.** A different key on the same
  finger costs a large penalty; the same hand on another finger a small one.
- **Selection uses that position alone.** The `Stats` class computes a
  symmetry and a finger "evenness" with strength weights, but its `total`,
  which ranks the genomes, returns only the position. The bonus is commented
  out.
- **The search is small.** The population holds 12 genomes.

The search also had human rules written into it. `genome.js` lists symbols
"that must be under the same hand", `t` and `h`, and the current file locks a
set of symbols to their Halmak positions before any mutation. The per-key
effort table came from the author's own experiment, which tracked his hands on
video.

The corpus was "a series of articles from various online media". The author
could not share it for copyright reasons, so nobody can rerun the search as it
was. The README's headline, `+134%` efficiency for Halmak against QWERTY, comes
from this private corpus and this fitness. The article on
[reading a layout README](article:reading-a-layout-readme-critically) looks at
that number in detail.

What did the search get right? Exactly what it measured: effort-weighted
travel. What did it miss? Rolls, skipgrams and redirects were not in the
fitness. Several independent analyzers later gave Halmak a much higher
same-finger rate than recent community layouts. The layout also swaps `C` and
`V` against QWERTY, which breaks the copy and paste shortcuts. Nothing in the
score knew about shortcuts.

## What did the analyzer and the human each decide in Graphite? {#graphite-the-analyzer-wins-on-letters-the-human-on-punctuation}

Graphite is by the GitHub user `rdavison`. Its README says it "was generated
through an algorithm", Oxey's analyzer Oxeylyzer. In its default settings,
Oxeylyzer produces the Sturdy layout. The author had "a few nitpicks" with
Sturdy, so they forked Oxeylyzer and changed its code "to try to filter out a
few bigrams I felt were problematic". After several attempts, that gave the
precursor of Graphite.

Then came the human test. The author learned the layout and spent "the next few
months" trying letter swaps "to see whether Oxeylyzer's decisions were
justified". The conclusion is striking: "I concluded that I was _not_ smarter
than Oxeylyzer, and ended up reverting nearly all my swaps."

But not all of them. The README names two limits of the analyzer: it "does not
consider punctuation layers" and it "does not consider the impact of modifier
keys such as `shift`". Two examples followed:

1. Around 70 words per minute on prose, `."` (a period, then a quote that
   needs Shift) turned out to be a frequent, uncomfortable pair. The analyzer
   could not see it, because it ignores Shift.
2. Moving `.` to the pinky fixed that, but hurt in code. In `Belt.List.Set`,
   `.` is followed by a capital, so the pinky had to go from `.` straight to
   right Shift. The author moved `.` back to the middle finger.

The author also kept every symbol on the same Shift level as on QWERTY. A fully
optimized layout they had used before put `{` under `3`, so the browser
shortcut `Cmd + {` became `Cmd + Shift + 3`, which takes a screenshot on macOS.
That is another thing a letter score does not measure.

So Graphite is a fair picture of the modern split: the generator placed the
letters, and the human fixed what the model left out.

## How was Gallium designed? {#gallium-designed-column-by-column}

Gallium, by GalileoBlues, "takes inspiration from nerps and tries to improve on
it in comfort and speed". Its README names no analyzer and no corpus. Its
decisions are written as reasons, not as an optimizer's output. One example is
putting `H` as the index letter of the vowel hand, to lower rolls, raise
alternation and bring the hands closer to balance. Later swaps are argued
from frequency: `X` and `Q` swapped because `QX` "never occurs" and `XQ`
"occurs rarely".

The same designer's next layout, Recurva, says how this kind of work happens.
It was found "accidently while exploring different composition's on Oxey's
Layout Playground", a website where you swap letters and see the statistics
change live. That is hand work with a fast calculator beside you. The method of
choosing which letters share a finger is the subject of
[column composition](article:column-composition).

Gallium's README also says something the others imply: the result is "extremely
similar" to Graphite. Two different methods, one generated and one built by
hand around columns, landed close to each other. Our reading, not the
designers' claim: with similar goals and similar data, both methods head for
the same few good arrangements.

## What does Ergopti's Optimizer leave to the designer? {#what-ergopti-s-optimizer-leaves-to-the-designer}

The [Optimizer in Ergopti Lab](page:lab-optimise) is built on the lessons
above. It scores every arrangement with the same engine and the same settings
as the Comparer, so it measures nothing by itself. The article
[how Ergopti scores a layout](article:how-ergopti-scores-a-layout) describes that
score. Several choices are left to you on purpose:

- **What may move.** By default only letters move. Digits, punctuation,
  symbols, the AltGr level and a dead key's layer each have their own switch,
  off by default. This mirrors Graphite's experience: punctuation is where
  analyzers are weakest.
- **What must stay.** You can pin keys, keep letters such as `z x c v` on their
  QWERTY keys, or keep a letter's Ctrl shortcut on its QWERTY key while the
  letter moves. Halmak paid for not doing that.
- **How far to go.** A change penalty can make the search pay for leaving its
  start layout, so "the best layout derived from AZERTY with the fewest
  changes" is a question it can answer. A hard limit on the number of moved
  keys is also available.
- **Whether to bother.** When a run ends, the page scores the existing layouts
  of its library on the same corpus and says whether one of them would already
  do the job, or how far the optimized layout leads.

The search methods include late acceptance (the default), simulated annealing,
hill climbing, tabu search and a genetic algorithm. Given the same start,
options, corpus, seed and iteration budget, a run gives the same result
everywhere, so it can be checked.

Ergopti itself was not generated. [How Ergopti began](article:how-ergopti-began) tells a
long hand-made evolution from Optimot through many numbered versions. Its changelog even
records version 2.1, where `C` and `G` swapped although the analyzers scored the change
a little worse, because the designer found it more comfortable in use.

## So, generated or hand-made? {#the-honest-answer}

Generators are very good at what they measure: letter placement against a clear
score on a fixed corpus. The three layouts above show where people still win:

1. **Choosing the score.** Halmak's result follows its fitness, for better and
   worse.
2. **What the model leaves out.** Shift, punctuation layers and code were hand
   work in Graphite.
3. **Shortcuts and learning.** No letter score sees `Cmd + Shift + 3`.
4. **Taste and the typist's hands.** Gallium's column choices and Ergopti's
   v2.1 swap are judgment calls.

A good process uses both: let the search do the counting, and write down every
human decision next to it.
