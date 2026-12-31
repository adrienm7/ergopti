---
type: article
slug: are-more-keyboard-rolls-better
locale: en
title: 'Keyboard rolls: is a layout with more of them better?'
summary: A roll is two keys in a row typed by two fingers of one hand. QWERTY has more of them than Dvorak and is no nicer for it, because most of its rolls change rows or stretch toward the middle. When you judge a layout, look at how good its rolls are, not only at how many it has.
description: What keyboard rolls are, what makes a good one, how many QWERTY, Dvorak, Colemak and Ergopti have, and how to design a layout with better ones.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson and Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Aalto University
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - roll
  - inward-roll
  - redirect
  - row-jump
  - alternation
related:
  - article:rolls-or-alternation
  - article:why-put-the-vowels-on-one-side
  - article:redirects-and-bad-redirects-sturdy
  - article:typing-metrics-explained
keywords:
  - keyboard rolls
  - inward rolls keyboard layout
  - Colemak rolls
  - what is a roll in typing
pages:
  - lab-compare
  - lab-optimise
---

Drum your fingers on the table, little finger first. That is a [roll](term:roll). On QWERTY, "were"
starts with a good one: W, E and R fall under three neighboring fingers of the left hand, each moving
before the last has finished. Then comes the second E, and the hand has to turn back.

## Why do people like rolls?

Because the fingers overlap. The second key goes down before the first is up, and two keystrokes feel
like one gesture. The 2018 study of 136 million keystrokes found this overlap in 40 to 70% of the
keypresses of fast typists, and it goes strongly with speed. It also happens from one hand to the
other, though, so it is no proof in favor of rolls alone.

Many typists prefer [inward rolls](term:inward-roll), from the little finger toward the index. That is a
common taste, not a measured law.

## Is a layout with more rolls better?

No. QWERTY is the proof.

| Layout  | Rolls                                      | Flat rolls                                  | Redirects                                          |
| ------- | ------------------------------------------ | ------------------------------------------- | -------------------------------------------------- |
| QWERTY  | {{data:rolls.qwerty.en_wikipedia_1m.all}}  | {{data:rolls.qwerty.en_wikipedia_1m.flat}}  | {{data:analysis.qwerty.redirect.en_wikipedia_1m}}  |
| Dvorak  | {{data:rolls.dvorak.en_wikipedia_1m.all}}  | {{data:rolls.dvorak.en_wikipedia_1m.flat}}  | {{data:analysis.dvorak.redirect.en_wikipedia_1m}}  |
| Colemak | {{data:rolls.colemak.en_wikipedia_1m.all}} | {{data:rolls.colemak.en_wikipedia_1m.flat}} | {{data:analysis.colemak.redirect.en_wikipedia_1m}} |
| Ergopti | {{data:rolls.ergopti.en_wikipedia_1m.all}} | {{data:rolls.ergopti.en_wikipedia_1m.flat}} | {{data:analysis.ergopti.redirect.en_wikipedia_1m}} |

The first two columns are shares of all key pairs, in a million sentences of English Wikipedia. We call a
roll flat when both keys are on the same row, with no stretch toward the middle and without pairing the
pinky with the ring finger.

QWERTY rolls as much as Colemak, but more than three quarters of its rolls fail that test. Its most
frequent one, IN, combines a jump down to the bottom row with a stretch. Colemak has nearly twice as many flat
ones, the most in this table.

Ergopti comes last here, just behind QWERTY. It was designed for French first, and its most frequent
English roll, TH, changes rows.

## What do rolls cost?

Look at the last column. A [redirect](term:redirect) makes one hand change direction within three
letters, as in "were" on QWERTY. The more letters a layout keeps on one hand, the more it rolls, and the
more it risks these turns.

Dvorak and Ergopti roll less because they [gather the vowels](article:why-put-the-vowels-on-one-side) on
one side. In exchange they have few redirects. Colemak takes the opposite deal. No solid measurement
settles which is better: the [debate](article:rolls-or-alternation) is old and the data thin.

## What makes a good roll?

1. **Two keys on the same row**, or a long finger on the upper one.
2. **Strong fingers**: index, middle and ring rather than the pinky.
3. **No stretch** toward the middle columns.
4. **A change of hand right after.** Two keys that roll, then the other hand, leave no room for a
   redirect.

The first rule is strict, and a change of row is not always unpleasant. Its merit is that it counts the
same way for every layout.

## How do you design for better rolls?

1. **Start from the pairs the language forces on you.** In English, TH, ND, ST and NT are the most common
   pairs of consonants. With one hand for the consonants, they will roll anyway.
2. **Give those letters the home row.** That is where rolls stay flat.
3. **Order the letters of a hand** so that frequent pairs move toward the index when you can.
4. **Check that the gain hides nothing**: same-finger pairs, a busy pinky, redirects.

The [Comparer](page:lab-compare) shows all these measures for any layout, and the
[Optimizer](page:lab-optimise) lets you decide how much each one counts.
