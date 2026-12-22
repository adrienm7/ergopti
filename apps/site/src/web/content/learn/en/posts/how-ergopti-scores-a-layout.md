---
type: post
slug: how-ergopti-scores-a-layout
locale: en
title: How Ergopti scores a layout
summary: Ergopti adds up many metrics into one score. Each metric gives points, plus or minus, times a weight you can change. Some costs grow with how bad a move is. A layout that cannot type every letter ranks last. The score is then turned into a mark where QWERTY reads 100.
description: How Ergopti's global layout score works, from weighted contributions and graded costs to access weights, incomplete layouts and the QWERTY-based mark.
related_terms:
  - weighted-score
  - layout-analyser
  - same-finger-bigram
  - dead-key
  - altgr
  - effort-model
related:
  - post:how-we-measure-sfb
  - post:why-ergopti-puts-e-where-it-is
  - article:typing-metrics-explained
  - article:what-is-keyboard-layout-optimisation
keywords:
  - keyboard layout score
  - how to compare keyboard layouts
  - layout analyzer weights
  - keyboard layout ranking
  - ergopti score
pages:
  - lab-compare
  - lab-optimise
  - ergopti-benchmarks
history:
  - path: packages/analysis/analyzer/docs/layout-analysis.md
    text: '## Global score'
sources:
  - title: Layout analysis engine (Global score, Graded costs, Mark, Ways of typing)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Default weights of the global layout score
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/score_weights.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Maintainer decisions
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/memory/maintainer-decisions.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Scores of the other layout analysers (Taken into the Ergopti score)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/docs/analyser-scores.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Cyanophage keyboard layout optimiser
    url: https://cyanophage.github.io/optimiser.html
    publisher: Cyanophage
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A [layout analyser](term:layout-analyser) measures dozens of things:
[same-finger bigrams](term:same-finger-bigram),
[rolls](term:roll), [redirects](term:redirect),
[finger load](term:finger-load), distance and more. To rank layouts you need
to combine them into one number. That number is a
[weighted score](term:weighted-score), and every choice in it is a judgement.

This post explains how the score in [Ergopti Lab](page:lab-compare) is built,
and which decisions the maintainer made along the way. One rule first: **the
weights are configuration, not measurements.** They say how much you care
about each metric. You can change all of them in the Comparer's score
settings, and the ranking follows your choice.

## One formula: sign × weight × value

Each metric `m` gives a contribution:

```text
contribution(m) = sign(m) × weight(m) × value(m)
total = Σ contributions
```

- The **sign** is +1 when higher is better (inward rolls, home-row use) and −1
  when lower is better (SFBs, distance).
- The **weight** is how many points one unit of the metric is worth: one
  percentage point, or one millimetre for distances. Every weight is a number
  of zero or more. A weight of 0 removes the metric from the score.
- The **value** is what the analyser measured on the chosen corpus and
  keyboard.

So a penalty metric takes points away and a reward metric adds them. The total
is the sum. In the Comparer, each contribution is shown beside its metric, so
you can see what pushes a layout up or down.

The defaults live in one file, `score_weights.json`, read by the site and the
app alike. For example, the SFB weight is {{data:analysis.weights.sfb}}, the
same-finger skipgram weight is {{data:analysis.weights.sfs}}, and the inward
roll weight is {{data:analysis.weights.roll_in}}. Why those values were chosen
is written in the repository's analyser study, section "Default weights".

## Floors: ignore tiny differences

A penalty metric can have a **floor**. Only the part above the floor costs
points:

```text
value(m) = max(0, metric − floor(m))
```

This idea comes from the Cyanophage optimiser. Its purpose is to stop tiny
gaps between two good layouts from deciding the rank. For example, with an SFB
floor, two layouts both under that floor would pay nothing for their SFBs.

By default every floor is 0, so the whole value counts. The maintainer kept
them at 0 on 2026-11-24. You can raise any floor in the score settings.

## Graded costs: not every SFB is equal

A single weight cannot say that one SFB is worse than another. On 2026-11-21,
the maintainer turned some weights into **scales**. The weight stays the base,
and a table of factors multiplies it for each kind of event:

- **SFB by rows crossed.** Same row, one row (home to top) or two rows and
  more (bottom to top). A two-row SFB costs
  {{data:analysis.grades.sfb.two_rows}} times the base.
- **Row jumps.** Two different fingers of one hand on different rows. This is
  what the maintainer calls a "skipgram" in French discussions, not the
  [same-finger skipgram](term:same-finger-skipgram). It is graded by the
  fingers (adjacent, one finger apart, index and pinky) times the rows (one,
  two or more). Its weight is {{data:analysis.weights.row_jump}}, half the SFB
  weight. One finger's own move is always an SFB, never a row jump, so nothing
  is counted twice.
- **Distance by finger.** A key's move costs less with the index than with the
  pinky.
- **Alternation switch.** Whether [alternation](term:alternation) earns points
  at all can be turned off.
- **Same-hand runs.** A [same-hand run](term:same-hand-run) costs more the
  longer it gets. Each keystroke weighs a multiplier set by the length of the
  run it is in: an alternation counts as one, a three-key run more, and so on.
  The maintainer's example of a bad run is a whole word typed by one hand.

The maintainer fixed the order of badness: an SFB over two rows, then an SFB
over one row, then a row jump on adjacent fingers, then one finger apart, then
index and pinky. A test in the repository pins this order. With every factor
at 1 and the two new weights at 0, the score is exactly the old flat one.

The starting factors were proposed from Cyanophage, genkey, Oxeylyzer and the
Keyboard Layout Optimizer, and shipped after a report on how they change the
ranking. They are still open to review by the maintainer.

## SFB travel and why the SFB weight changed

On 2026-11-19 the maintainer set the SFB weight to
{{data:analysis.weights.sfb}} and added
[same-finger travel](term:same-finger-travel) with a weight of
{{data:analysis.weights.sfb_distance}} per millimetre. The reason: a long or
pinky SFB is worse than a short index one, and a flat weight cannot say so.
With these two numbers, about half the cost of a one-key index SFB is flat and
half follows its travel. A higher travel weight was tried the same day and
dropped, because it moved every total too far. The decision record says to
tune these two numbers rather than go back to a flat SFB weight. How the
travel is measured is in [How we measure SFB](post:how-we-measure-sfb).

## Access weights: the cost of AltGr and dead keys

How a character is reached matters too. Three **access weights** price it, per
character typed that way:

| Weight           | Default                                  | Applies when                           |
| ---------------- | ---------------------------------------- | -------------------------------------- |
| `modifier_usage` | {{data:analysis.weights.modifier_usage}} | Shift or AltGr is held.                |
| `altgr_usage`    | {{data:analysis.weights.altgr_usage}}    | AltGr is held, on top of the above.    |
| `dead_key_usage` | {{data:analysis.weights.dead_key_usage}} | The character is typed via a dead key. |

The position of the [AltGr](term:altgr) key or the
[dead key](term:dead-key) is also costed like any press: its distance, its
finger and its pairs. So a dead key on the same finger as the letter before it
also makes an SFB.

With the defaults, a direct key, even off centre, beats a dead key; a dead key
beats AltGr; and both beat an SFB. If you type differently, change the
weights. Setting `altgr_usage` below `dead_key_usage` makes AltGr preferred.

These three weights do one more job. When a layout offers several ways to type
a character, the engine picks the cheapest way in each context. The access
weights decide that choice, so they are the user's: changing one makes the
Comparer type the layouts again, rather than just recompute the score. The
other weights only rank; the choice of ways uses their defaults, so a ranking
change never changes how text is typed.

## Incomplete layouts rank last

On 2026-11-17 the maintainer added a hard rule. A layout that cannot type the
space, every letter a–z and every letter A–Z on the chosen keyboard is
**incomplete**. Each case is checked on its own: a layout with `a` but no way
to type `A` lacks `A`. Any way counts (a dead key, a chord, another level). A
typographic substitute does not.

An incomplete layout ranks after every complete one, whatever its score, and
the Comparer says what it lacks. The reason is that the proportional penalty
for unsupported characters, weighted {{data:analysis.weights.unsupported}},
was not enough on its own: a version of Ergopti without `k`, `w` and `z` lost
only a few points and still ranked well, even though nobody could use it.

Accented letters, digits and symbols are not required. They only take the
`unsupported` penalty. So an English layout still ranks normally on a French
text. The required set belongs to the layout model, not to the corpus: a
letter the text never uses is still required. On a board that lacks keys, the
characters on those keys are missing too.

## Small bonuses for coverage and simplicity

On 2026-11-16 the maintainer added two small bonuses, kept apart from the
effort metrics:

- **Coverage.** The number of distinct characters a layout can type by any
  way, divided by a fixed cap of {{data:analysis.model.coverage_cap}}, at most
  100 %. The cap is fixed, not the best of the layouts compared, so a layout's
  value never depends on the others. Its weight,
  {{data:analysis.weights.coverage_bonus}}, keeps the whole bonus smaller than
  one point of SFB. A test checks that a toy layout with many characters and
  SFBs ranks below a tiny one without SFBs.
- **Simplicity.** The mean of three rules that can be checked objectively:
  accents on their base letter's key, paired signs like `(` and `)` side by
  side, and digits in order. Its weight is
  {{data:analysis.weights.simplicity}}. Vaguer ideas, such as "consistent layer
  logic", were left out because no definition avoids encoding one layout's own
  design.

## From points to a mark

Points alone mean little to a reader. On 2026-11-24 the maintainer chose a
**mark** indexed on [QWERTY](term:qwerty), on the same corpus, board and
settings:

```text
cost = − total
mark = 100 × (2 − cost / cost(QWERTY))
```

QWERTY always reads 100. A layout that costs 23 % less than QWERTY reads 123.
A layout that costs nothing reads 200, and there is no ceiling. The mark is
linear in the total, so it ranks layouts exactly as their totals do. A ratio
was rejected: good layouts cost close to zero, which would give huge marks and
no value at all at zero. If QWERTY's own cost is zero or less (a toy text, or
settings that only reward), the analyser refuses to give a mark rather than
invent one.

## Try your own weights

In [Compare layouts in Ergopti Lab](page:lab-compare), open the score settings
on the Home tab. Change a weight, a floor or a grade: the ranking updates.
Your settings, grades included, can be saved in a settings file and loaded
again. The
[optimiser](page:lab-optimise) uses the same score as its goal, so new
weights also change what it looks for.

A different score is not a wrong score. Other analysers weigh things in their
own way, and Ergopti Lab shows their scores next to its own. The useful
question is not "which layout is best?" but "which layout fits what I care
about?".

## What to keep in mind

- Each metric adds sign × weight × value; the total is their sum.
- Weights are settings that state preferences, not facts about a layout.
- Floors (off by default) ignore small differences; graded costs make some
  moves cost more than others.
- AltGr and dead keys are costed per character, and these weights also decide
  how a character with several ways is typed.
- A layout that cannot type every letter and the space ranks last.
- The mark puts QWERTY at 100 on the same corpus and settings.
