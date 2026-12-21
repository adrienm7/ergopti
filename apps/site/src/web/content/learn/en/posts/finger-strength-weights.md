---
type: post
slug: finger-strength-weights
locale: en
title: 'Finger strength weights: whose hands are in the model?'
summary: Many layout scores weigh each finger by how strong or fast it is. Those weights come from someone's hands. Semimak's came from its author's own timing, and many users later struggled with its ring-finger keys. Workman, BEAKL and Ergopti encode finger strength differently. Ergopti Lab lets you change the targets.
description: How Semimak, Workman, BEAKL and Ergopti weigh fingers, what went wrong when weights came from one typist, and how to set your own finger targets.
related_terms:
  - finger-load
  - finger-imbalance
  - pinky-load
  - effort-model
  - hand-balance
  - weighted-score
related:
  - post:how-ergopti-scores-a-layout
  - post:engram-measured-preferences
  - post:column-composition
  - article:typing-ergonomics-and-rsi
keywords:
  - finger strength keyboard layout
  - finger dexterity weights
  - semimak ring finger
  - ideal finger load keyboard
  - pinky load keyboard layout
pages:
  - lab-compare
  - lab-optimise
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Finger strength weights: whose hands are in the model?'
  - path: docs/research/layouts/semimak.md
    text: Dexterity weights measured on one person carry that person's hands into
sources:
  - title: Semimak
    url: https://www.semilin.dev/blog/semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: Reflection on Semimak, 3 months later
    url: https://www.semilin.dev/blog/reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: 200 WPM - Final Reflection on Semimak
    url: https://www.semilin.dev/blog/final-reflection-on-semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: genkey config.toml
    url: https://raw.githubusercontent.com/semilin/genkey/master/config.toml
    publisher: semilin/genkey
    accessed: 2026-12-21
  - title: The Workman Keyboard Layout Philosophy
    url: https://workmanlayout.org/
    publisher: OJ Bucao
    accessed: 2026-12-21
  - title: BEAKL (Deskthority wiki)
    url: https://deskthority.net/wiki/BEAKL
    publisher: Deskthority
    accessed: 2026-12-21
  - title: Keyboard effort grid (file history)
    url: https://deskthority.net/wiki/File:Keyboard_effort_grid.png
    publisher: Deskthority
    accessed: 2026-12-21
  - title: keyboard-genetics src/stats.js
    url: https://raw.githubusercontent.com/kaievns/keyboard-genetics/master/src/stats.js
    publisher: kaievns/keyboard-genetics
    accessed: 2026-12-21
  - title: Canary README
    url: https://raw.githubusercontent.com/Apsu/Canary/main/README.md
    publisher: Apsu/Canary (AKL community)
    accessed: 2026-12-21
  - title: Gallium README
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/README.md
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-21
  - title: Layout analysis engine (Metrics, fingering profiles, ideal finger load)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Analysis model (ideal_finger_load, same_finger_factor)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/analysis_model.json
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Your index finger is stronger and faster than your pinky. Almost every layout
score uses that fact, by giving each finger a weight or a target share of the
work. But someone has to choose those numbers, and they come from real hands:
often the designer's own. This post follows four ways of weighting fingers,
one honest post-mortem, and what Ergopti Lab lets you change.

## Why finger weights exist

A [finger load](term:finger-load) is the share of all key presses that one
finger makes. If every finger did the same amount, the pinkies would do as much
as the index fingers, which almost nobody finds comfortable. So analysers do one
of two things:

- **give each finger a cost**, so a press or a same-finger move on a weak
  finger counts more; or
- **give each finger a target share**, and measure how far a layout is from it.
  That gap is [finger imbalance](term:finger-imbalance).

Both are part of an [effort model](term:effort-model). Both need numbers that
somebody chose.

## Semimak: weights measured on one typist

Semimak is an English layout released in July 2021 by semi (semilin), made with
semi's own analyser, genkey. The release post calls Semimak "the pioneer of
DSFB and weighted finger dexterity".

The weighting was measured, not guessed. semi used "a basic script that NotGate
wrote to test how quickly I can move each of my fingers". To test the middle
finger, for example, semi typed `eded` over and over on QWERTY and read the
keys per second. Those speeds then weighted each finger's movement in the
score.

genkey's configuration file today still holds a per-finger dexterity line, in
keys per second, from pinky to index: `1.5, 3.6, 4.8, 5.5`, mirrored for the
other hand. These are the tool's current defaults, not necessarily the exact
2021 settings.

### The post-mortem

Three months later, semi wrote a frank reflection. The ring fingers were "the
biggest issue people had with the layout overall". Semimak's `lr'` and `oa.`
columns "will cause a lot of movement", and many users struggled. semi's
conclusion: "I now believe that I am simply lucky to have more dexterous ring
fingers than average." It was, in semi's words, "my biggest oversight".

A year later, the final reflection went further. Semimak was "closely modeled
around my personal finger dexterity", and the learning tournament may have
given people the impression it was the "best layout". The closing line is the
best summary of this whole topic:

> What matters is not how well the layout fits the metrics, it's how well the
> metrics fit you.

The method was sound: measure real fingers. The sample was one person.

## Workman: rules about finger shape

Workman, published by OJ Bucao in 2010, does not use measured speeds. It
describes each finger in words:

| Finger | Workman's profile  |
| ------ | ------------------ |
| Index  | very strong, short |
| Middle | strong, very long  |
| Ring   | weak, long         |
| Pinky  | weak, short        |

From that table come rules. Put more frequent keys under stronger fingers. If a
finger must move up or down, let long fingers reach up and short fingers fold
down. Lighten the right pinky, which Bucao calls "one of the weakest" yet "one
of the most used" fingers on common layouts. Workman also grades every key from
1 to 5, but publishes the grades only as images.

These rules describe an average hand, not one typist's. That makes them easier
to share, and harder to test.

## BEAKL: keep the pinky almost idle

BEAKL, a series of layouts begun in 2016 by Xay Voong, goes furthest against
the pinky. The Deskthority wiki's account says a speed-typing site showed each
finger's speed, and the pinky was slow even on its home key. So BEAKL's theory
calls the home pinky "extremely slow, weak, and uncomfortable" and sets hard
limits:

- each pinky column and each inner index column gets no more than 5% of the
  presses;
- both pinkies together do no more than 10% of the work;
- the common letters go in a 9-key "home block" of the ring, middle and index
  fingers.

Its effort grid, which gives every key a cost, was revised several times. The
wiki keeps the file's history, and each version widened the gap between the
home block and the pinky. A layout is sensitive to these few cost numbers, and
the grid's own history shows how much they were debated.

## Two more designers on pinkies and rings

Weights also appear as plain design rules in READMEs:

- **Canary** limits the pinky's top- and bottom-row work, because the pinky
  "grows in a wide range of lengths across the population", as its README puts
  it.
- **Gallium** accepts some extra pinky and ring work as "a necessary evil", and
  its designer urges caution for people "who have chronic issues with their
  pinky and ring fingers", pointing them to Colemak.

And one counter-example: Halmak's code computes a finger "evenness" with
strength weights from pinky to index, but its ranking does not use it. The
weights exist in the file and play no part in the result.

## Ergopti: a target you can change

Ergopti's analyser uses both kinds of weight, and makes both visible.

**A target load.** Each finger has an ideal share of the presses (thumbs
aside). The `finger_imbalance` metric is half the sum of the gaps between each
finger's real share and its ideal. The default targets, from the analyser's
model file:

| Finger | Ideal share (left)                           | Ideal share (right)                          | Ergopti, French Wikipedia (left)                         | Ergopti, French Wikipedia (right)                        |
| ------ | -------------------------------------------- | -------------------------------------------- | -------------------------------------------------------- | -------------------------------------------------------- |
| Pinky  | {{data:analysis.model.ideal_finger_load.lp}} | {{data:analysis.model.ideal_finger_load.rp}} | {{data:analysis.ergopti.finger_load_lp.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rp.fr_wikipedia_1m}} |
| Ring   | {{data:analysis.model.ideal_finger_load.lr}} | {{data:analysis.model.ideal_finger_load.rr}} | {{data:analysis.ergopti.finger_load_lr.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rr.fr_wikipedia_1m}} |
| Middle | {{data:analysis.model.ideal_finger_load.lm}} | {{data:analysis.model.ideal_finger_load.rm}} | {{data:analysis.ergopti.finger_load_lm.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_rm.fr_wikipedia_1m}} |
| Index  | {{data:analysis.model.ideal_finger_load.li}} | {{data:analysis.model.ideal_finger_load.ri}} | {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_ri.fr_wikipedia_1m}} |

On that corpus, Ergopti's finger imbalance is
{{data:analysis.ergopti.finger_imbalance.fr_wikipedia_1m}}.

The default follows a rule the maintainer set: each hand does half the work,
the index does at least as much as the middle finger, the middle at least as
much as the ring finger, the ring at least as much as the pinky, and each
pinky stays under 8%. The build refuses a default that breaks it.

**A same-finger cost per finger.** When one finger types two keys in a row,
the same-finger travel is multiplied by a factor: pinky
{{data:analysis.model.same_finger_factor.pinky}}, ring
{{data:analysis.model.same_finger_factor.ring}}, middle
{{data:analysis.model.same_finger_factor.middle}}, index
{{data:analysis.model.same_finger_factor.index}}. These factors come from the
Cyanophage optimiser. The post on
[how Ergopti scores a layout](post:how-ergopti-scores-a-layout) shows how they
enter the score.

::demo{name="finger-load-heatmap"}

**Your hands, not ours.** Lessons like Semimak's are why these numbers are
settings, not constants. In the [Comparer](page:lab-compare), the ideal finger
load is editable under the weights. You set eight targets; the page analyses
again once they add up to 100%. The engine keeps the order from index down to
pinky, but the hand shares and the pinkies' targets are your choice. A
fingering profile can also change which finger presses which key and where
each finger rests. The [Optimiser](page:lab-optimise) scores with the same
settings, so a layout searched with your targets is fitted to them.

What the engine does not do yet is fit a cost to your own measured typing
speed per pair of keys, as Semimak's timing script did per finger. That remains
an open item in our research notes. The post on
[Engram's measured preferences](post:engram-measured-preferences) looks at
another way to bring real typists into the model.

## What to take away

1. **Every finger weight is a choice.** Ask where it came from: one typist, a
   rule of thumb, or a test of many people.
2. **One person's hands are a risky model.** Semimak's author says so
   openly, and the ring-finger columns are the evidence.
3. **Pinkies get the strongest rules.** Workman, BEAKL, Canary and Gallium all
   treat them specially, in different ways.
4. **Make the weights yours.** If your ring finger or pinky is unusually strong
   or weak, change the targets before you trust a ranking.

If a finger hurts when you type, layout weights are not the answer: see a
health professional. The article on
[typing ergonomics and RSI](article:typing-ergonomics-and-rsi) summarises what
medical sources say.
