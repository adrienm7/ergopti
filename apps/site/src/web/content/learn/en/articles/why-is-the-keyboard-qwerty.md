---
type: article
slug: why-is-the-keyboard-qwerty
locale: en
title: Was QWERTY really designed to slow typists down?
summary: No. The first typewriters were sold to telegraph operators, who had to write as fast as Morse code came in, so slowing them down made no sense. The layout changed bit by bit from 1868 to 1882. Compared with thousands of random layouts, QWERTY does not even keep common letter pairs apart.
description: Where the QWERTY layout comes from, why the "slow down the typist" story does not hold, and what a comparison with 4,000 random keyboards shows.
category: layouts
sources:
  - title: On the Prehistory of QWERTY (Koichi and Motoko Yasuoka, ZINBUN 42, 2009/2010)
    url: https://repository.kulib.kyoto-u.ac.jp/server/api/core/bitstreams/dc434be9-80cd-499b-a984-f9fa35954c3b/content
    publisher: Kyoto University
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - qwerty
  - azerty
  - dvorak
  - same-finger-bigram
related:
  - article:dvorak-claims-and-the-fable-of-the-keys
  - article:what-is-keyboard-layout-optimization
  - article:how-to-choose-a-keyboard-layout
  - article:the-afnor-2019-azerty-standard
keywords:
  - why is the keyboard qwerty
  - was qwerty designed to slow typists down
  - qwerty myth
  - who invented qwerty
  - why are keyboards not alphabetical
pages:
  - lab-compare
---

The story is everywhere: early typewriters jammed, so their inventor scattered the common letters to slow
people down. It is neat, and the evidence is against it. We looked at what historians found, then tested
the idea on the layout itself.

## Where does QWERTY come from?

From about fourteen years of changes, not from one plan. Koichi and Motoko Yasuoka, of Kyoto University,
followed the machines, the patents and the newspapers of the time:

- **1868.** Christopher Latham Sholes and his partners ship their first machine to the head of a telegraph
  school in Chicago. It has 28 keys, like a small piano, in alphabetical order.
- **1870 to 1873.** The keys move several times, partly to suit telegraph operators.
- **1874.** Remington releases the Sholes & Glidden Type-Writer. Its top row already reads QWERTY.
- **1882.** A new model moves M next to N and exchanges C and X, partly to get around patents. That is
  today's order of the letters.
- **1893 to 1898.** Five leading makers join forces and all adopt QWERTY. It becomes the standard.

## Why does the "slow down" story not hold?

Because of who bought the machine. An operator receiving Morse code has to write as fast as the sender
sends. A keyboard built to slow them down would have been useless for the job it was sold for. The
Yasuokas call the idea nonsense.

There is a softer version: the letters were arranged so that neighboring type bars would not clash. It
fails a simple test too. The Yasuokas measured where the bars of common pairs sat inside the machine. T and
H were on opposite sides, as the story predicts. But E and R, the second most common pair, were side by
side.

## Does QWERTY keep common letters apart?

We tried it on the keys. We threw the 26 letters of QWERTY at random on the same 26 keys, 4,000 times, and
compared each result on a million sentences of English Wikipedia.

| Measure                                        | QWERTY                                             | Average of the random keyboards                           |
| ---------------------------------------------- | -------------------------------------------------- | --------------------------------------------------------- |
| Distance between two letters in a row, in keys | {{data:chance.qwerty.en_wikipedia_1m.distance}}    | {{data:chance.qwerty.en_wikipedia_1m.distance_random}}    |
| Pairs of letters typed by one finger           | {{data:chance.qwerty.en_wikipedia_1m.same_finger}} | {{data:chance.qwerty.en_wikipedia_1m.same_finger_random}} |

On distance, QWERTY is what you would get by chance. It neither spreads common pairs nor gathers them.

On the second line it does better than {{data:chance_rank.qwerty.en_wikipedia_1m.same_finger_beaten}} of the random keyboards. That cannot have been a
goal: typing with eight fingers was first taught around 1882, when the letters were already in place. It may be
luck, or a side effect of choices nobody wrote down.

Two limits. This looks at the keys, not at the bars inside the machine, whose order was different. And it
counts pairs of letters only, where our other articles count every key, so the figures differ a little.

## So is QWERTY a good layout?

It is better than chance and far from the best. Modern layouts bring
[same-finger pairs](article:how-to-avoid-same-finger-bigrams) down to between one and three percent, and keep about
twice as many presses on the home row. Whether they make you faster is another question, with a
[less exciting answer](article:dvorak-claims-and-the-fable-of-the-keys).

## Why do we still use it?

Because everyone learned it. In the Yasuokas' account, Teletype machines took QWERTY over in the 1910s, and
later served as computer terminals. Each new machine copied the one people already knew. Nothing in your
computer needs it: the layout is a setting, and [you can change it](article:how-to-choose-a-keyboard-layout).
