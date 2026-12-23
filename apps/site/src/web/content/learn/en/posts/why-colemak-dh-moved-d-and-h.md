---
type: post
slug: why-colemak-dh-moved-d-and-h
locale: en
title: Why Colemak-DH moved D and H
summary: Colemak kept D and H in the two center columns, which the index fingers reach with a sideways move. Workman's author objected in 2010, and Colemak-DH answered in 2014 by moving them where the index curls down instead. An effort model backs that choice. The same reasoning applies to French consonants.
description: Why Colemak left D and H in the center columns, why Workman and Mod-DH objected, and how an effort model ranks those keys, with lessons for French.
related_terms:
  - colemak-dh
  - colemak
  - workman
  - lateral-stretch-bigram
  - angle-mod
  - effort-model
related:
  - post:row-stagger-canary-apt-angle-mod
  - post:scissors-four-definitions
  - post:finger-strength-weights
  - post:what-french-needs-from-a-layout
  - article:how-to-choose-a-keyboard-layout
keywords:
  - why colemak dh
  - colemak vs colemak dh
  - colemak d h centre column
  - colemak mod dh effort model
  - workman vs colemak h e
pages:
  - lab-compare
  - lab
  - ergopti
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Why Colemak-DH moved D and H'
  - path: packages/layout/layouts/docs/research/colemak-dh.md
    text: Mod-DH shows how a well-chosen effort model changes which keys count as
sources:
  - title: Colemak, Easy to learn
    url: https://colemak.com/Easy_to_learn
    publisher: Colemak
    accessed: 2026-12-22
  - title: Colemak FAQ
    url: https://colemak.com/FAQ
    publisher: Colemak
    accessed: 2026-12-22
  - title: A different philosophy in designing keyboard layouts
    url: https://viralintrospection.wordpress.com/2010/09/06/a-different-philosophy-in-designing-keyboard-layouts/
    publisher: OJ Bucao (Workman)
    accessed: 2026-12-22
  - title: Colemak Mod-DH
    url: https://colemakmods.github.io/mod-dh/
    publisher: ColemakMods
    accessed: 2026-12-22
  - title: Typing Effort Model
    url: https://colemakmods.github.io/mod-dh/model.html
    publisher: ColemakMods
    accessed: 2026-12-22
  - title: Comparison of layouts
    url: https://colemakmods.github.io/mod-dh/compare.html
    publisher: ColemakMods
    accessed: 2026-12-22
  - title: Mod-DH for Colemak (forum thread)
    url: https://forum.colemak.com/post/15897
    publisher: Colemak forum
    accessed: 2026-12-22
  - title: Ergo mods
    url: https://dreymar.colemak.org/ergo-mods.html
    publisher: DreymaR's Big Bag of Keyboard Tricks
    accessed: 2026-12-22
  - title: Workman Keyboard Layout???? (forum thread)
    url: https://forum.colemak.com/post/6772
    publisher: Colemak forum
    accessed: 2026-12-22
  - title: Informations sur la disposition Ergopti
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
  - title: Layout analysis engine (Metrics)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-22
---

Colemak is one of the most popular alternatives to QWERTY. Yet its most
famous variant exists to fix one thing: the two letters `D` and `H` sitting in
the middle of the keyboard. Moving them sounds tiny. It took an argument that
began in 2010, a new effort model and several revisions. This post tells why
the center columns are hard, how [Colemak-DH](term:colemak-dh) decided where
D and H should go, and what that means for French.

## Colemak's constraint: stay close to QWERTY

[Colemak](term:colemak), released by Shai Coleman in 2006, was built to be
easy to learn for QWERTY typists. Its "Easy to learn" page lists the rules:
keys stay "a key or two away from their QWERTY position"
(except E, P and Y), only two keys
change hands, and shortcuts such as Ctrl+Z, X, C and V stay where they are.

Under those rules, `H` stays on its QWERTY key and `D` moves one key, to
QWERTY `G`. Both land in the **center columns**, the inner keys of each index
finger (QWERTY `T G B` and `Y H N`). Colemak's pages give no reason for this
spot. It looks like a side effect of the "move as little as possible" rule,
but that is our reading, not the designer's.

## The criticism: a sideways move for common letters

In 2010, OJ Bucao switched to Colemak and found their hands "moving too much
laterally". In the post that introduced the Workman layout, Bucao named the
culprit: `H` to the right of `N` and `E`. Typing `HE`, Bucao wrote, "forced the
hand to make a very unnatural sideways twisting motion from the wrist". Bucao
called `HE` the second most frequent English bigram after `TH`. Workman's
answer was to rebuild the layout, putting rarer letters in the center
columns.

Not everyone agreed. In the Colemak forum's Workman thread, Shai disputed the
wrist-twist argument: in Shai's view, twisting the wrist means typing the wrong
way.

Four years later, a Colemak user, SteveP, took the criticism without leaving
Colemak. In November 2014 SteveP posted "Mod-DH for Colemak" and wrote that `D`
in its new place "feels especially good". The project page explains: `D` and
`H` are the 8th and 10th most common English letters, yet Colemak "places
them in the center columns, which means a lateral motion of the hand is
required".

## The fix: curl down instead of reaching sideways

Mod-DH moves `D` and `H` down to the bottom row, under the index fingers:

- `D` goes to the left index's bottom key (QWERTY `V`, or `C` with the angle
  mod);
- `H` swaps with `M`, so `H` lands on QWERTY `M`, a short curl from the home
  key;
- `G` returns to its QWERTY place, and `B` moves up.

The key point: **no letter changes finger**. So Colemak's low
[same-finger bigram](term:same-finger-bigram) rate is kept, and Colemak users
relearn only a few keys. The project says this cuts use of the center columns
"by about half". On standard boards, Mod-DH relies on the
[angle mod](term:angle-mod); DreymaR's guide calls the combination
"CurlAngle", "the Colemak-DH standard for row-staggered keyboards". The
story of those revisions, from DHm to DHk and back, is in
[Row stagger is not a bug](post:row-stagger-canary-apt-angle-mod).

## How an effort model decides

"Easier" needs a measure. The Mod-DH project wrote a **Typing Effort Model**
to rank every key. Its main ideas, in the project's own terms:

1. **Fingers do not rest at the key centers.** Using the geometry of the
   column-staggered Atreus keyboard, the model places the index's natural rest
   about a third of a key below the home row, and the middle finger a little
   above. So "it's slightly easier for the middle finger to reach the upper
   row, and also significantly easier for the index finger to reach down the
   C and M keys".
2. **Sideways costs more than curling.** Motion across the forearm needs the
   whole hand to move, so the model multiplies lateral distance by 2.0, more
   than any finger factor (index 1.0, middle 1.1, ring 1.3, pinky 1.6).
3. **Distance follows Fitts's law.** Effort grows with the logarithm of the
   distance, measured to the nearest point of an activation area inside the
   key, not its center.

Put together, the model favors a short downward curl of the index over a
sideways reach into the center column. The comparison page even calls the new
D and H positions "of almost home key quality". That is the case for moving
`D` and `H`.

The project is open about the limits. Its comparison page says the efforts
and penalties are the author's "estimations based on personal experience and
discussions with others", notes that the scoring rewards the key locations
Mod-DH optimizes, and adds: "A cynic might even argue that it is easy to win a
competition when you choose your own scoring system!" A model written by the designer of the layout it
judges will tend to agree with that designer. Read it as a clear statement of
assumptions, not as a measurement of hands.

::demo{name="lateral-stretch-visualiser"}

## What our analyzer sees {#what-our-analyser-sees}

Ergopti's analyzer has no per-key effort grid, so it cannot reproduce the
Mod-DH model. It does measure the [lateral stretch](term:lateral-stretch-bigram),
which counts pairs where a finger reaches into the index's inner column or a
pinky's outer keys. On one English corpus and the ISO board:

| English Wikipedia sample (our engine) | Lateral stretch                                  | Same-finger bigrams                              |
| ------------------------------------- | ------------------------------------------------ | ------------------------------------------------ |
| QWERTY                                | {{data:analysis.qwerty.lsb.en_wikipedia_1m}}     | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}     |
| Colemak                               | {{data:analysis.colemak.lsb.en_wikipedia_1m}}    | {{data:analysis.colemak.sfb.en_wikipedia_1m}}    |
| Colemak-DH                            | {{data:analysis.colemak_dh.lsb.en_wikipedia_1m}} | {{data:analysis.colemak_dh.sfb.en_wikipedia_1m}} |
| Workman                               | {{data:analysis.workman.lsb.en_wikipedia_1m}}    | {{data:analysis.workman.sfb.en_wikipedia_1m}}    |

Since Mod-DH moves no letter to another finger, its SFB should match
Colemak's; the change shows up in the lateral stretch instead. A center-column share, the figure Mod-DH and Workman both quote, is
not yet a metric of our engine.

## What it means for French

French uses other consonants than English, so the letters change, but the
reasoning carries over: frequent consonants should not sit where the hand has
to shift sideways, and the index finger reaches down more easily than up.

Ergopti's site makes the same argument in French. Its method notes that on
AZERTY and QWERTY the `C` key is easier to reach than `R`, because "the left
index moves down more easily than up" (our translation). Its version 2.0
swapped the right hand's top and bottom rows for the same reason: the long
middle and ring fingers reach up more easily, the shorter index reaches down.
In the current layout, Ergopti puts `D` on QWERTY's `M` key, the very spot
Mod-DH chose for `H`, and keeps its center columns for less frequent keys
such as `B`, `F`, `V`, `K`, `M` and the period.

Here is how the French side compares on our French corpus:

| French Wikipedia sample (our engine) | Lateral stretch                                  |
| ------------------------------------ | ------------------------------------------------ |
| AZERTY                               | {{data:analysis.azerty.lsb.fr_wikipedia_1m}}     |
| Colemak-DH                           | {{data:analysis.colemak_dh.lsb.fr_wikipedia_1m}} |
| Bépo                                 | {{data:analysis.bepo.lsb.fr_wikipedia_1m}}       |
| Ergopti                              | {{data:analysis.ergopti.lsb.fr_wikipedia_1m}}    |

Colemak-DH was made for English, so its French row is only a curiosity. For
what French asks of a layout as a whole, read
[What French needs from a layout](post:what-french-needs-from-a-layout).

## What to keep in mind

- Colemak left `D` and `H` in the center columns, most likely to stay close
  to QWERTY.
- Workman's author criticized the sideways `HE` in 2010; Mod-DH fixed it
  within Colemak in 2014 without moving any letter to another finger.
- The Mod-DH effort model ranks bottom-row index keys above the center
  columns, and its author admits the model favors the mod's own choices.
- The same idea, index down rather than sideways, shaped Ergopti's French
  consonants.
