---
type: post
slug: scissors-four-definitions
locale: en
title: 'Scissors: one word, four definitions'
summary: Analyzers all report "scissors", but they do not count the same finger moves. Some count only the longer finger reaching lower, some count every two-row jump, and some add pinky and ring moves of one row. The same layout can score several times higher in one tool than another, and none of them is wrong.
description: Why the scissor share of one layout varies so much between analyzers, from the AKL doc and Oxeylyzer to Ergo-L and Ergopti.
related_terms:
  - scissor
  - half-scissor
  - pinky-ring-bigram
  - row-jump
  - lateral-stretch-bigram
  - layout-analyser
related:
  - post:how-we-measure-sfb
  - post:redirects-and-bad-redirects-sturdy
  - post:row-stagger-canary-apt-angle-mod
  - post:testing-a-layout-analyser
  - article:typing-metrics-explained
keywords:
  - keyboard layout scissors definition
  - full scissor half scissor
  - scissor bigram keyboard
  - why do analyzers give different scissors
  - pinky ring scissor
pages:
  - lab-compare
  - lab
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Scissors: one word, four definitions'
  - path: packages/analysis/analyzer/docs/research/metrics.md
    text: The largest real disagreements are scissors (four finger-pair rules), the
sources:
  - title: Keyboard layouts doc, 3rd edition (chapter 6, Scissors)
    url: https://docs.google.com/document/d/1W0jhfqJI2ueJ2FNseR4YAFpNfsUM-_FlREHbpNGmC2o
    publisher: AKL community
    accessed: 2026-12-22
  - title: Oxeylyzer README (Scissors)
    url: https://raw.githubusercontent.com/O-X-E-Y/oxeylyzer/main/README.md
    publisher: O-X-E-Y (Oxeylyzer)
    accessed: 2026-12-22
  - title: Ergo-L layout analyser source (layout-analyzer.js)
    url: https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/code/layout-analyzer.js
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Glossaire (Ciseau)
    url: https://ergol.org/ressources/glossaire/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Analyseur
    url: https://ergol.org/stats/
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Layout analysis engine (Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Informations sur la disposition Ergopti
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

Your fingers are not the same length. When a short finger reaches up while a
long one curls down on the same hand, the move feels cramped. Typists call it
a [scissor](term:scissor). Every serious analyzer has a number for it, and
here is the catch: they do not agree on which moves count. This post lines
up four definitions and shows why one layout's figure can change several
times over between tools.

## Why the word is hard to pin down

The Keyboard Layouts Doc, a large guide written by the AKL (alternative
keyboard layouts) community, says it outright. Unlike a plain
[row jump](term:row-jump), where any finger goes up while another goes down,
scissors "are intrinsically subjective as not everyone will agree on which
up-down motions are comfortable or not". A row-jump count is easy to agree
on. It also punishes many moves that feel fine. So most designers penalize
only _some_ up-down moves, and that "some" is where tools part ways.

Four questions decide a definition:

1. **How many rows apart?** Two rows only, or one row too?
2. **Which way round?** Only when the longer finger is the lower one, or both
   ways?
3. **Which finger pairs?** Neighbors only, or also fingers with one finger
   between them?
4. **Special cases?** Pinky and ring are often treated apart.

## Definition 1: the "wrong order" rule (AKL doc)

The doc's **full scissor bigram** has two keys two rows apart, where "the
finger that prefers being higher is not". It lists the cases: the middle
finger lower than any other finger, or the ring finger lower than the pinky
or the index. Non-neighbor pairs count, but the doc says neighbors matter
most. A one-row version is a [half scissor](term:half-scissor), "much less
problematic".

The doc then discusses moves some people would add anyway, such as the pinky
lower than the ring finger, or the ring lower than the middle. It also notes
that the angle matters: a steep scissor feels like a scissor, a shallow one
more like a [lateral stretch](term:lateral-stretch-bigram).

## Definition 2: every two-row jump of neighbors (Oxeylyzer) {#definition-2-every-two-row-jump-of-neighbours-oxeylyzer}

Oxeylyzer's README calls scissors "kind of a loosey goosey pattern": adjacent
keys "jumping up or down 2 rows". Its examples are QWERTY `u,`, `ex` and `qx`.
It removes a few pairs (QWERTY `im`, `in` and, with the angle mod, `ec`) and
adds two (QWERTY `qs` and `pl`). The direction of the jump mostly does not
matter here.

Take QWERTY `ex`. `E` is the left middle finger on the top row, `X` the left
ring finger on the bottom row. The longer finger is the higher one, so the AKL
doc's wrong-order rule does not count it as a full scissor. Oxeylyzer does.

The doc also mentions keysolve, a community tool that differs from its own
rule in one point: it counts every ring–middle pair as a scissor, whichever
finger is higher. We could not open keysolve's source, so we rely on the
doc's description.

## Definition 3: any two-row jump, plus pinky–ring (Ergo-L)

The Ergo-L glossary defines a scissor ("ciseau") as a bigram "needing an
uncomfortable row change", with QWERTY or AZERTY `cr` as the example. Its
analyzer's code is wider than the doc's:

- any two keys of one hand, on different fingers, two or more rows apart,
  whether the fingers are neighbors or not;
- for the pinky and the ring finger, any row change at all, except pinky on
  the home row with the ring finger on the top row (a code comment says
  QWERTY `aw` "is fine");
- a scissor that also needs a stretch to an outer or inner column is reported
  as an **extended scissor**.

So on Ergo-L's page, QWERTY `qs` (pinky top, ring home) is a scissor, while
`aw` is not.

## Definition 4: longer finger lower, neighbors only (Ergopti) {#definition-4-longer-finger-lower-neighbours-only-ergopti}

Ergopti's analyzer follows the AKL doc's order rule but splits the cases into
three metrics:

- `scissors`: one hand, neighboring fingers, the longer finger two or more
  rows below the shorter one (lengths: middle, then ring, index, pinky);
- `half_scissors`: the same, one row apart;
- `pinky_ring`: any pinky–ring pair on one hand, same row included, like
  Oxeylyzer's `pinky_ring_bigrams`.

A one-row pinky–ring scissor lands in both `half_scissors` and `pinky_ring`.
Every scissor is also a row jump.

## The same pairs under four rules

Here is how a few QWERTY pairs fare. "Yes" means the rule counts the pair as a
scissor of some kind.

| QWERTY pair | Fingers and rows                      | AKL doc    | Oxeylyzer   | Ergo-L         | Ergopti                     |
| ----------- | ------------------------------------- | ---------- | ----------- | -------------- | --------------------------- |
| `cr`        | middle bottom, index top              | yes (full) | yes         | yes            | yes (`scissors`)            |
| `ex`        | middle top, ring bottom               | no         | yes         | yes            | no                          |
| `qs`        | pinky top, ring home                  | yes (half) | yes (added) | yes            | yes (half and `pinky_ring`) |
| `aw`        | pinky home, ring top                  | no         | no          | no (exception) | `pinky_ring` only           |
| `xr`        | ring bottom, index top (not adjacent) | yes (full) | no          | yes            | no                          |

Read down any column and you see a different total. A layout with many `ex`
moves looks fine under one rule and poor under another.

::demo{name="scissor-visualiser"}

## Why one figure can change several times over

Put those rules on a whole text and the gaps add up. A rule that counts both
directions roughly doubles the candidate pairs. A rule that adds non-neighbor
fingers adds more. A rule that counts one-row pinky–ring moves adds a frequent
class on its own. On top of that, each tool divides by a different total and
reads a different corpus, as
[How we measure SFB](post:how-we-measure-sfb) explains for SFB.

Our own numbers, on one corpus and the ISO board, give a sense of scale
between the three parts of our rule:

| Our engine                    | Full scissors                                         | Half scissors                                              | Pinky–ring                                              |
| ----------------------------- | ----------------------------------------------------- | ---------------------------------------------------------- | ------------------------------------------------------- |
| QWERTY, English Wikipedia     | {{data:analysis.qwerty.scissors.en_wikipedia_1m}}     | {{data:analysis.qwerty.half_scissors.en_wikipedia_1m}}     | {{data:analysis.qwerty.pinky_ring.en_wikipedia_1m}}     |
| Colemak-DH, English Wikipedia | {{data:analysis.colemak_dh.scissors.en_wikipedia_1m}} | {{data:analysis.colemak_dh.half_scissors.en_wikipedia_1m}} | {{data:analysis.colemak_dh.pinky_ring.en_wikipedia_1m}} |
| AZERTY, French Wikipedia      | {{data:analysis.azerty.scissors.fr_wikipedia_1m}}     | {{data:analysis.azerty.half_scissors.fr_wikipedia_1m}}     | {{data:analysis.azerty.pinky_ring.fr_wikipedia_1m}}     |
| Ergopti, French Wikipedia     | {{data:analysis.ergopti.scissors.fr_wikipedia_1m}}    | {{data:analysis.ergopti.half_scissors.fr_wikipedia_1m}}    | {{data:analysis.ergopti.pinky_ring.fr_wikipedia_1m}}    |

A "scissors" figure from another tool should be compared with whichever of
these columns matches its rule, and even then only loosely.

## The keyboard changes the answer too

Scissors are about rows, so the board's shape matters. On a row-staggered
board, the left hand's bottom row sits at a steep angle, and the AKL doc notes
that some scissors feel worse on the left hand for that reason. The
[angle mod](term:angle-mod) moves the bottom-left letters one key over, so a
pair's angle changes. On an [ortholinear keyboard](term:ortholinear-keyboard) the same
letters make different moves. Ergopti's own history shows this: in version
2.0 the right-hand top and bottom rows were swapped because the long middle
and ring fingers reach up more easily than down, while the shorter index
reaches down more easily. That is a scissor argument made without the word.
How row stagger shapes layouts is told in
[Row stagger is not a bug](post:row-stagger-canary-apt-angle-mod).

## Which definition should you trust?

None is wrong. They encode different opinions about hands:

- The AKL doc and Ergopti encode "longer fingers prefer to be higher".
- Oxeylyzer encodes "big jumps between neighbours feel bad, whichever way".
- Ergo-L encodes "the pinky and ring finger are fragile, and any two-row jump
  hurts".

If a scissor figure matters to your choice, find out which rule produced it.
Better, type the pairs yourself. Your own hands are the last word on what
feels cramped.

## What to keep in mind

- "Scissors" has no single definition; four common rules differ on rows,
  direction, finger pairs and pinky–ring moves.
- QWERTY `ex` is a scissor for Oxeylyzer and Ergo-L, not for the AKL doc or
  Ergopti.
- Ergopti splits its rule into full scissors, half scissors and pinky–ring
  pairs.
- Compare scissor figures only within one tool, one corpus and one board.
