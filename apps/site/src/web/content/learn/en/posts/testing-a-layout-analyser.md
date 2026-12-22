---
type: post
slug: testing-a-layout-analyser
locale: en
title: How we test a layout analyser, mirrors and reversed texts
summary: An analyser's bug hides inside a believable percentage. We check Ergopti's analyser in three ways, tiny texts counted by hand, whole-text tests that flip a layout or reverse a text and know what must stay the same, and comparisons with other tools' published values.
description: How we check Ergopti's layout analyser with hand-counted examples, mirrored layouts, swapped rows, reversed texts and other analysers' published values.
related_terms:
  - layout-analyser
  - same-finger-bigram
  - roll
  - alternation
  - same-hand-run
  - n-gram
related:
  - post:how-we-measure-sfb
  - post:how-ergopti-scores-a-layout
  - post:keeping-shortcuts-on-the-left
  - post:reproducing-lillian-malts-1977-tables
  - post:scissors-four-definitions
  - article:typing-metrics-explained
keywords:
  - keyboard layout analyzer accuracy
  - how to test a keyboard layout analyzer
  - metamorphic testing keyboard metrics
  - why keyboard analyzers disagree
  - same finger bigram calculation check
pages:
  - lab
  - lab-compare
  - ergopti-benchmarks
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Testing an analyser: mirrors, reversals and published values'
  - path: packages/analysis/analyzer/docs/research/metrics.md
    text: 'Findings of the property tests'
sources:
  - title: Layout analysis engine (Model, Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Hand-computed metric vectors
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/ergoptia/_shared/tests/corpus/layout_analysis/metric_vectors.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Study of the public keyboard layout analysers (Fidelity of the reproductions)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysers/report.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergo-L analyser source (layout-analyzer.js)
    url: https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/code/layout-analyzer.js
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Analyseur (Ergo-L)
    url: https://ergol.org/stats/
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: 'Metamorphic Testing: A New Approach for Generating Next Test Cases'
    url: https://arxiv.org/abs/2002.12543
    publisher: T. Y. Chen, S. C. Cheung, S. M. Yiu (HKUST-CS98-01)
    accessed: 2026-12-22
  - title: Oxeylyzer README (Alternates and Alternates Sfs)
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-22
  - title: Keyboard Layouts Doc (Markdown port)
    url: https://raw.githubusercontent.com/aoi-buh/Keyboard-Layouts-Doc/main/README.md
    publisher: aoi-buh
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A [layout analyser](term:layout-analyser) prints numbers like "1.2 % same-finger
bigrams". Nobody can check such a number by eye. If the code puts one key
pair in the wrong class, the result is still a believable percentage, just a
wrong one. So how do we know Ergopti's analyser counts what it claims to
count? We test it in three layers, from tiny to large.

## Layer 1: tiny texts counted by hand

The first layer is a file of short examples, each with the answer worked out
by hand from the metric's definition. There are a few dozen of them. Three
real ones, all on QWERTY on an ISO keyboard:

| Text | Expected result                                     | Why                                            |
| ---- | --------------------------------------------------- | ---------------------------------------------- |
| `ed` | 100 % [same-finger bigram](term:same-finger-bigram) | `e` and `d` are both on the left middle finger |
| `ee` | 0 % SFB, 100 % same-key repeat                      | the same key twice is a repeat, not an SFB     |
| `as` | 100 % inward roll                                   | left pinky then left ring, toward the index    |

These pin each definition down on a case where everyone can see the answer.
They catch the plain mistakes: a wrong finger, a repeat counted as an SFB, a
roll in the wrong direction. What they cannot catch is a rule that is only
wrong on rare pairs, which a toy text never contains.

## Layer 2: tests that know what must not change

For whole texts, we cannot work out the answer by hand. But we often know how
the answer must behave when we change the input in a controlled way. T. Y.
Chen and colleagues named this [metamorphic
testing](https://arxiv.org/abs/2002.12543). Our property test runs it on the
first chapter of _Alice's Adventures in Wonderland_, lower-cased to the 30
keys of the main letter block, with QWERTY and Colemak-DH placed on that
block.

### The mirror

Take a layout and flip it left to right: the left pinky's keys go to the right
pinky, and so on. On an [ortholinear](term:ortholinear-keyboard) board, where
both hands are geometrically the same, every metric must stay equal, with the
two hands' shares swapped.

There is one planned exception: `shortcut_left`, which rewards Ctrl shortcuts
on the left hand ([why](post:keeping-shortcuts-on-the-left)). The test
requires that metric to change, so a mirror that changed nothing would fail.

On a normal ISO keyboard, the rows are staggered and not symmetric. There,
only the two metrics that measure travel distance in millimetres may differ.
If anything else moved, a rule would depend on the hand when it should not.

### The row swap

Swap the top and bottom rows of every column. Each key keeps its finger, so
every metric that depends only on which finger types each key must stay the
same: same-finger bigrams and skipgrams, repeats, hand changes, rolls,
[alternation](term:alternation), redirects and finger loads.

The test also checks that some row-dependent metric, such as home-row use or
scissors, did move. As the test's own comment puts it, a check that cannot
fail proves nothing.

### The reversed text

Read the text backwards. An inward [roll](term:roll) such as `as` becomes the
outward `sa`, so inward and outward rolls must swap exactly. Every other
bigram and trigram metric must stay the same, because reversing a text keeps
which fingers meet, only not in which order.

One metric does move: the [same-hand run](term:same-hand-run) measure,
`hand_run`. That is not a bug, and the reason is worth a paragraph.

### Why runs are not symmetric in time

The analyser does not keep a whole text. It keeps tables of
[n-grams](term:n-gram): how often each character, pair and triple appears.
A same-hand run can be six or ten keys long, longer than any triple. So the
analyser estimates run lengths by chaining the tables: from each pair and
triple, it estimates how likely the run is to continue. That chain is built
forward, from one key to the next. Read backward, the same text gives
slightly different estimates. Exact run lengths would need longer n-grams,
which the corpus format does not store. So the test allows `hand_run` to move
by up to 2 % between a text and its reverse, and treats more as a failure.

### Partitions and a plain re-count

Two more checks complete this layer:

- **Partitions.** Every key pair is exactly one of: same-finger bigram,
  repeat, hand change, inward roll or outward roll. These five shares must sum
  to 100 %. The six trigram classes must too.
- **The oracle.** A short, separate piece of code in the test counts SFB,
  repeat, hand change and alternation directly from the text, the simplest way
  possible, following the definitions of the community's Keyboard Layouts
  Doc. The analyser must match it to floating-point precision.

That re-count found something. Our alternation includes a trigram like
left-right-left where the first and last keys share a finger. Some tools, such
as cmini and Oxeylyzer, print those apart. Our design document's wording had
left this unclear, so the document now says it plainly. The test did not find
a bug in the code; it found a gap in the words.

## Layer 3: other tools' numbers

The last layer compares with other analysers. Our study of the public
analysers ran many of them on the same texts and compared their outputs with
our reproductions of their metrics. For several tools, cmini and a200 among
them, the reproduction matches to floating-point precision. For others, the
gap left is explained, such as the tool's printed rounding or a feature
approximated from shorter n-grams.

The property test adds one check against published values. The Ergo-L
analyser computes its statistics from its own English and French tables. We
load those same tables into our analyser and measure QWERTY. Our SFB and
repeat shares must stay within a fixed bound of Ergo-L's published values.
They are not equal, and should not be: Ergo-L divides by every pair of
characters, including pairs the layout cannot type, and our analyser leaves
those out. A gap larger than the bound would mean one of our definitions
moved.

This is why we never compare one tool's number with another's directly.
Each tool divides by a different total and draws its classes differently
([how we measure SFB](post:how-we-measure-sfb)).

## What tests cannot tell you

These tests prove that the code does what its definitions say. They do not
prove that the definitions match comfort. Whether a scissor should count when
the rows are one apart, or how much an SFB should weigh, are design choices.
Tests keep the analyser honest about those choices; they cannot make them for
us ([four ways to define a scissor](post:scissors-four-definitions)).

## What to take away

- Hand-counted examples pin each definition on a case anyone can check.
- Metamorphic tests check whole texts by knowing what must stay the same:
  a mirrored layout, swapped rows, a reversed text.
- Same-hand runs move a little under reversal because they are estimated from
  short n-grams; the test bounds that move.
- Comparisons with other tools need the same denominator before the numbers
  mean anything. You can see the analyser's results in the [Lab](page:lab).
