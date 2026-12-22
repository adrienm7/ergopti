---
type: post
slug: sfb-versus-effort
locale: en
title: 'SFB against effort: two ways to say "hard to type"'
summary: Some tools call a layout hard when fingers travel far or use weak keys. Others call it hard when one finger types two keys in a row. Halmak and BEAKL won on the first kind of model and lose on the second. This post shows how each model works and why the two disagree.
description: How effort models (carpalx, BEAKL, Halmak) and same-finger metrics (SFB, SFS) judge keyboard layouts, and why they rank layouts differently.
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - effort-model
  - travel-distance
  - layout-analyser
  - weighted-score
related:
  - post:how-we-measure-sfb
  - post:how-ergopti-scores-a-layout
  - post:same-finger-skipgrams-after-sfb
  - post:finger-strength-weights
  - article:typing-metrics-explained
  - article:what-is-keyboard-layout-optimisation
keywords:
  - sfb vs effort keyboard layout
  - carpalx typing effort model
  - beakl effort grid
  - halmak keyboard layout sfb
  - same finger bigram metric
pages:
  - lab-compare
  - ergopti-benchmarks
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'SFB against effort: two ways to say « hard to type »'
  - path: docs/research/layouts/halmak.md
    text: 'Distance is tracked but not scored'
sources:
  - title: Carpalx, typing effort model
    url: https://mk.bcgsc.ca/carpalx/?typing_effort
    publisher: Martin Krzywinski, BC Cancer Genome Sciences Centre
    accessed: 2026-12-22
  - title: Carpalx, model parameters
    url: https://mk.bcgsc.ca/carpalx/?model_parameters
    publisher: Martin Krzywinski, BC Cancer Genome Sciences Centre
    accessed: 2026-12-22
  - title: Halmak README
    url: https://raw.githubusercontent.com/kaievns/halmak/master/README.md
    publisher: Nikolay Nemshilov
    accessed: 2026-12-22
  - title: keyboard-genetics README
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/README.md
    publisher: Nikolay Nemshilov
    accessed: 2026-12-22
  - title: keyboard-genetics src/config.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/config.js
    publisher: Nikolay Nemshilov
    accessed: 2026-12-22
  - title: keyboard-genetics src/runner.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/runner.js
    publisher: Nikolay Nemshilov
    accessed: 2026-12-22
  - title: keyboard-genetics src/stats.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
    publisher: Nikolay Nemshilov
    accessed: 2026-12-22
  - title: BEAKL (Deskthority wiki)
    url: https://deskthority.net/wiki/BEAKL
    publisher: Deskthority
    accessed: 2026-12-22
  - title: Keyboard effort grid image and its file history (Deskthority wiki)
    url: https://deskthority.net/wiki/File:Keyboard_effort_grid.png
    publisher: Deskthority
    accessed: 2026-12-22
  - title: Semimak
    url: https://www.semilin.dev/blog/semimak
    publisher: semilin
    accessed: 2026-12-22
  - title: What makes a keyboard layout good?
    url: https://www.semilin.dev/blog/layout-quality
    publisher: semilin
    accessed: 2026-12-22
  - title: Keyboard effort grids, post by stevep99 (Colemak forum)
    url: https://forum.colemak.com/post/23833/
    publisher: Colemak forum
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

"Hard to type" sounds simple. It is not. One family of tools asks how far
your fingers travel and how weak the fingers doing the work are. Another asks
how often one finger must type two different keys in a row. A layout can do
very well on the first question and badly on the second. Halmak and BEAKL are
the clearest examples. Here is how each model works, in its authors' terms.

## Two questions behind one word

An **effort model** gives every key a cost. Keys far from the
[home row](term:home-row), or under the pinky, cost more. Some models also
add a cost for awkward sequences. The layout's score is the total cost of
typing a text. See [effort model](term:effort-model).

A **same-finger metric** counts events. A
[same-finger bigram](term:same-finger-bigram) (SFB) is two different keys in
a row on one finger, like `ed` on QWERTY's left middle finger. A
[same-finger skipgram](term:same-finger-skipgram) (SFS) is the same thing
with one key in between. These metrics do not care much about distance. They
care that the finger has to do two jobs back to back.

The two ideas overlap. Most effort models add a penalty for same-finger
moves. But the size of that penalty decides everything, as we will see.

## Carpalx: base, penalty and path

[Carpalx](https://mk.bcgsc.ca/carpalx/?typing_effort), by Martin Krzywinski,
is the classic effort model. It removes the spaces, cuts the text into
overlapping groups of three letters (triads), and adds up three parts for
each triad:

1. **Base effort**: the finger travel distance for each key.
2. **Penalty**: extra cost for the hand, the row and the finger. In the
   default parameter set, the pinky's finger penalty is 1, the ring
   finger's 0.5, and the index and middle finger's 0. The bottom row costs
   more than the top row.
3. **Stroke path**: how the three keys flow. It scores hand alternation, row
   changes and finger order. In the finger part, "all different, monotonic"
   is the best class. "Same finger, key repeat" is class 5 and "same finger,
   no key repeat" is class 7, the worst.

So carpalx does see same-finger moves. But they are one part of one term,
mixed with distance and row costs. The author is honest about it: the path
scores are described on the page as "very subjective". A layout can keep a
fair number of SFBs and still win on carpalx if its keys are close and its
fingers strong.

## BEAKL: an effort grid in three versions

[BEAKL](https://deskthority.net/wiki/BEAKL), started by Xay Voong in 2016,
builds on a per-key effort grid. Its theory is clear about its goals. The
home pinky is "extremely slow, weak, and uncomfortable to type". Common
letters belong in a nine-key "home block" under the ring, middle and index
fingers. Each pinky column and each inner index column should take at most
5% of key presses. The bottom ring and index keys are "extremely fast" and
should not be avoided.

The grid's file history on Deskthority keeps three versions. Here is the left
hand, pinky to inner index, as uploaded in March 2016, October 2016 and
October 2017 (lower is easier):

| Row    | March 2016          | October 2016    | October 2017      |
| ------ | ------------------- | --------------- | ----------------- |
| Top    | 0.9 0.1 0.1 0.1 0.3 | 9 1 1 1 5       | 12 1 1 1 5        |
| Home   | 0.5 0 0 0 0.2       | 5 0.5 0.5 0.5 2 | 5 0.5 0.5 0.5 1.5 |
| Bottom | 0.7 0.2 0.4 0.2 0.5 | 9 2 3 1 5       | 7 2 5 1.5 7       |

The two later grids set the pinky and inner columns far above the home
block. The last one still raised some costs and lowered others: the top pinky
went from 9 to 12, the bottom pinky from 9 to 7. The wiki says the recommended layouts were then generated with an
optimiser called AdNW/Opt. A grid like this rewards putting frequent letters
on strong fingers. It says nothing directly about two letters landing on the
same finger.

## Halmak: how much text fits in a budget

[Halmak](https://raw.githubusercontent.com/kaievns/halmak/master/README.md),
by Nikolay Nemshilov (2016), was generated by a genetic algorithm in the
`keyboard-genetics` project. Its README lists goals such as low finger
distance, low same-finger and same-hand "overheads", and a design that
accounts for finger strength.

The code shows what the score really is. The program types the text key by
key and adds each key's effort until it reaches a fixed budget
(`EFFORT_LIMIT`, 3,000,000 in `config.js`). The score is how many characters
it typed before the budget ran out. Penalties are added on the way. When
a different key follows on the same finger, the program adds the previous
key's effort plus one, times 10. On the same hand but another finger, it adds
the same amount times 1. A smaller one applies
right after a Shift press. Finger distance is added up and reported, but it
does not enter the total that ranks layouts.

The README claims Halmak is 134% more efficient than QWERTY. That number
comes from `keyboard-genetics` itself, on a corpus of online articles that
was never published, so nobody can rerun it. It also uses Halmak's own idea
of efficiency. It cannot be compared with any other tool's number.

## A shift to SFB and SFS

Some layout authors moved the weight the other way. semilin, the author of
[Semimak](https://www.semilin.dev/blog/semimak) (released in 2021), found the plain SFB rate
"somewhat superficial", because the finger and the distance matter. Their
tool, genkey, scores a weighted finger speed: SFBs plus skipgrams with a
smaller weight for each extra gap, scaled by distance and by each finger's
measured dexterity. Later, the same author wrote that "there is absolutely no
reason for a layout to have above 2% SFB"
([What makes a keyboard layout good?](https://www.semilin.dev/blog/layout-quality)).

Effort grids drew criticism too. Colemak Mod-DH's author, stevep99, wrote in
2021 that they had "critiqued many of the existing models", naming the
carpalx, Workman and BEAKL ones, and offered their own grid
([Colemak forum](https://forum.colemak.com/post/23833/)).

Neither side is simply right. Effort grids are a guess about hands, often one
person's hands. SFB counts ignore distance and finger strength unless you add
weights, and then they become effort models again.

## The same layouts on both questions

Here are the same layouts measured by our analyser on the same English
Wikipedia sample. Our analyser has no per-key effort grid, so travel
distance stands in for the effort side. Read each column on its own: they
answer different questions.

| Layout     | SFB                                            | SFS                                            | Travel per character (mm)                           |
| ---------- | ---------------------------------------------- | ---------------------------------------------- | --------------------------------------------------- |
| QWERTY     | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}   | {{data:analysis.qwerty.sfs.en_wikipedia_1m}}   | {{data:analysis.qwerty.distance.en_wikipedia_1m}}   |
| Dvorak     | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}   | {{data:analysis.dvorak.sfs.en_wikipedia_1m}}   | {{data:analysis.dvorak.distance.en_wikipedia_1m}}   |
| Colemak    | {{data:analysis.colemak.sfb.en_wikipedia_1m}}  | {{data:analysis.colemak.sfs.en_wikipedia_1m}}  | {{data:analysis.colemak.distance.en_wikipedia_1m}}  |
| Workman    | {{data:analysis.workman.sfb.en_wikipedia_1m}}  | {{data:analysis.workman.sfs.en_wikipedia_1m}}  | {{data:analysis.workman.distance.en_wikipedia_1m}}  |
| Halmak 2.2 | {{data:analysis.halmak.sfb.en_wikipedia_1m}}   | {{data:analysis.halmak.sfs.en_wikipedia_1m}}   | {{data:analysis.halmak.distance.en_wikipedia_1m}}   |
| BEAKL 15   | {{data:analysis.beakl_15.sfb.en_wikipedia_1m}} | {{data:analysis.beakl_15.sfs.en_wikipedia_1m}} | {{data:analysis.beakl_15.distance.en_wikipedia_1m}} |
| Ergopti    | {{data:analysis.ergopti.sfb.en_wikipedia_1m}}  | {{data:analysis.ergopti.sfs.en_wikipedia_1m}}  | {{data:analysis.ergopti.distance.en_wikipedia_1m}}  |

BEAKL was designed for boards with thumb keys and extra layers, and Halmak
for a standard board, so a row-staggered ISO board is not their home ground.
You can redo the comparison on other boards in
[Compare layouts in Ergopti Lab](page:lab-compare). How SFB is counted there
is in [How we measure SFB](post:how-we-measure-sfb), and how many metrics
become one score is in
[How Ergopti scores a layout](post:how-ergopti-scores-a-layout).

## What to keep in mind

- "Effort" and "same-finger" are two different questions. A layout tuned on
  one can do badly on the other.
- Carpalx mixes distance, finger and row penalties and a path term; the path
  scores are, in the author's word, subjective.
- BEAKL's grid avoids the pinky and inner columns; its three revisions show
  how much a few cost numbers can move.
- Halmak's score is the text typed within an effort budget; its "+134%"
  only holds for that model and a private corpus.
- Semimak's author weighs same-finger moves, with and without a key in
  between, by distance and finger speed.
- Ask any score for its definition, its corpus and its tool before you
  compare it with another.
