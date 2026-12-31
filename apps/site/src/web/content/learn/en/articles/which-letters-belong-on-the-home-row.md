---
type: article
slug: which-letters-belong-on-the-home-row
locale: en
title: Which letters belong on the home row?
summary: We counted the choices of hundreds of layouts made for English. Seven letters are almost always under a resting finger, A, E, I, N, R, S and T. The eighth place is the real debate. H gets it in about half of the layouts and O in over a third, although O is the more frequent letter.
description: Which letters keyboard layouts put on the home row, counted over hundreds of English layouts, why O is often left out, and which finger gets E.
category: layouts
sources:
  - title: Layout library of the analyzer
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/analysis/analyzer/catalog/common/layout_library.json
    publisher: Ergopti repository
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - home-row
  - home-row-usage
  - character-frequency
  - bigram
related:
  - article:most-used-keys-on-a-keyboard
  - article:why-put-the-vowels-on-one-side
  - article:how-to-avoid-same-finger-bigrams
  - article:why-ergopti-puts-e-where-it-is
keywords:
  - best home row letters
  - home row keyboard layout letters
  - most common letters home row
  - design a keyboard layout
pages:
  - lab-compare
  - lab-optimise
---

Eight fingers rest on eight keys, and a letter placed there needs no travel at all. Who deserves those keys?
Instead of adding an opinion, we counted what designers chose. Our analyzer knows
{{data:letters.en.count}} different layouts made for English.

## Which letters do designers agree on?

::figure{name="letters" layouts="en"}

Seven letters are nearly everywhere: A, S, E, T, N, I and R. QWERTY gives a resting finger to two of them only,
A and S.

One caution: many of these layouts descend from one another, so part of this agreement is inherited rather than
worked out again each time.

## Why is O so often left out?

By frequency it should be in. In our English text the most common letters are, in order,
{{data:examples.top_letters.en_wikipedia_1m}}. Yet only {{data:letters.en.o.resting}} of the layouts rest a finger on O,
against {{data:letters.en.h.resting}} for H, which is rarer.

Two things may explain it. H follows T all the time, so it helps to have both close at hand. And when the
[vowels share one side](article:why-put-the-vowels-on-one-side), A, E, I and O fight for four keys that a
designer may want for something else. Colemak keeps O and leaves H out. Dvorak keeps both,
and gives up I and R instead.

## Which finger gets which letter?

There is one strong habit: E goes to a middle finger in {{data:letters.en.e.finger_share}} of the layouts. T goes to an
index finger in {{data:letters.en.t.finger_share}}.

For the others no finger wins clearly. S sits under a ring finger in {{data:letters.en.s.finger_share}} of the
layouts, A under a pinky in {{data:letters.en.a.finger_share}}. That is because a letter shares its finger with the keys
above and below, and [same-finger pairs](article:how-to-avoid-same-finger-bigrams) decide the rest.

## Do French layouts choose the same letters?

::figure{name="letters" layouts="fr"}

Seven are the same. The eighth is U, and almost everyone agrees on it: French uses it far more, in _que_, _ou_ or
_une_. A home row tuned for one language is rarely the best for another.

## What does it mean for your own layout?

1. **Start from the seven.** There is little left to invent there.
2. **Choose between H and O on purpose**, by looking at the pairs each one forms with its neighbors.
3. **Do not trust frequency alone.** A letter is worth as much as the ones it meets.
4. **Save your effort for the other rows**, where designers hardly ever agree.

The [Optimizer](page:lab-optimise) starts from a layout and searches for the rest. The [Comparer](page:lab-compare)
tells you what the result is worth.
