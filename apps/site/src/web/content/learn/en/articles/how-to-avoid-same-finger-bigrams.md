---
type: article
slug: how-to-avoid-same-finger-bigrams
locale: en
title: 'Same-finger bigrams: what are they, and how to avoid them?'
summary: A same-finger bigram is two different keys in a row pressed by one finger, such as E then D on QWERTY. The finger must let go, move and press again, so nothing overlaps. A layout has few of them when letters that often meet sit on different fingers.
description: What same-finger bigrams (SFBs) are, why they slow typing, the worst ones on QWERTY, and how to design a keyboard layout with few of them, with figures.
category: metrics
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson and Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Aalto University
    accessed: 2026-12-23
last_reviewed: 2026-12-23
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - same-key-repeat
  - bigram
  - corpus
related:
  - article:what-is-keyboard-layout-optimization
  - article:column-composition
  - article:rolls-or-alternation
  - article:same-finger-skipgrams-after-sfb
keywords:
  - same finger bigram
  - what is SFB keyboard
  - how to reduce same finger bigrams
  - worst QWERTY bigrams
pages:
  - lab-compare
  - lab-optimise
---

Type "need" on QWERTY. E and D belong to the same finger, the left middle one: it presses E, lets go,
drops a row and presses D. That last step is a same-finger bigram, or SFB. The first E to the second
is not one, because the finger stays on its key: that is a [repeat](term:same-key-repeat).

## Why do same-finger bigrams slow you down?

With two fingers, the second one can already be moving while the first presses. With one finger,
everything waits. A 2018 paper on 136 million keystrokes sums up the earlier studies, mostly of professional typists: pairs typed by two hands were about 80 ms faster than pairs typed by one finger.

That figure comes from the typewriter era. The same paper finds that
the gap between one hand and two has shrunk for people typing today. It gives no new figure for a
single finger.

Do they also tire the hand? They add movement, since the finger travels instead of resting. We found
no study that measures the fatigue caused by these pairs alone, so we do not promise less pain from
having fewer.

## Which ones are the worst on QWERTY?

Those of the left middle finger, which holds E, D and C.

::figure{name="same-finger" layout="qwerty" corpus="en_wikipedia_1m"}

Same-finger bigrams make up {{data:analysis.qwerty.sfb.en_wikipedia_1m}} of all key pairs in our
English text, and the five pairs above account for almost half of that. The trouble is not spread
over the keyboard: it comes from a few common letters that share a finger.

## How do other layouts compare?

| Layout  | Same-finger bigrams                           | Most frequent one                                                                                         |
| ------- | --------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| QWERTY  | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}  | {{data:same_finger.qwerty.en_wikipedia_1m.pair_1}}, {{data:same_finger.qwerty.en_wikipedia_1m.share_1}}   |
| Dvorak  | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}  | {{data:same_finger.dvorak.en_wikipedia_1m.pair_1}}, {{data:same_finger.dvorak.en_wikipedia_1m.share_1}}   |
| Ergopti | {{data:analysis.ergopti.sfb.en_wikipedia_1m}} | {{data:same_finger.ergopti.en_wikipedia_1m.pair_1}}, {{data:same_finger.ergopti.en_wikipedia_1m.share_1}} |
| Colemak | {{data:analysis.colemak.sfb.en_wikipedia_1m}} | {{data:same_finger.colemak.en_wikipedia_1m.pair_1}}, {{data:same_finger.colemak.en_wikipedia_1m.share_1}} |

All four are measured on a million sentences of English Wikipedia. For English alone, Colemak does
better here than Ergopti, which also has to serve French. Another tool may print other numbers for
the same layouts; [how we count](article:how-we-measure-sfb) explains why.

## How much can moving two letters change?

More than you might expect. We tried all 325 ways of exchanging two letters of QWERTY. The best one
is E and L: that single exchange brings same-finger bigrams from
{{data:analysis.qwerty.sfb.en_wikipedia_1m}} down to
{{data:exchange.el.qwerty.en_wikipedia_1m.sfb}}.

E leaves D and C, which it meets all the time, for the right ring finger, where O and the period are
its neighbors. L meets D and C far less often than E does. The result is still no good layout, but it shows
where the gain is: in deciding who shares a finger with E.

## How do you design a layout with few of them?

1. **Start from a text you really type.** Pairs change with the language. Colemak, tuned for English,
   goes from {{data:analysis.colemak.sfb.en_wikipedia_1m}} to
   {{data:analysis.colemak.sfb.fr_wikipedia_1m}} on French, where U and E meet constantly.
2. **Think in fingers, not in keys.** A finger's cost is the sum of the pairs its letters form.
   Choose the letters of each finger first, then their exact keys. This is called
   [column composition](article:column-composition).
3. **Place E before anything else.** It meets almost every letter. Give it neighbors it rarely meets.
4. **Watch the index fingers.** Each one holds two columns, so six letters and many more pairs.
5. **Count the period and the comma.** They follow common letters, and a tool that ignores them hides
   real pairs.
6. **Accept the least bad pair.** On Ergopti, C had to share a finger with one of four common
   consonants. Its author kept [CT](article:ergopti-known-compromises-in-key-placement), knowingly.

The [Optimizer](page:lab-optimise) of the Lab runs this search by itself, and the
[Comparer](page:lab-compare) lists the remaining pairs of any layout.

## Should you aim for zero?

No. Below one or two percent, each further gain costs something else: a common letter on a weak
finger, more awkward stretches, or shortcuts out of place. Look at the
[same finger used one key later](article:same-finger-skipgrams-after-sfb) too, since a layout can win on
one count and lose on the other.

Keyboard logic can remove some of what is left. Ergopti+ adds a repeat key and a few rules after the
comma, and [other layouts](article:magic-keys-adaptive-keys-and-combos) use similar tricks. They need
software and practice, which not everyone wants.
