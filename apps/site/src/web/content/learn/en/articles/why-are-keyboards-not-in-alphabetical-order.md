---
type: article
slug: why-are-keyboards-not-in-alphabetical-order
locale: en
title: Why aren’t keyboards in alphabetical order?
summary: The first typewriters did start in alphabetical order, and France tried it again on 110,000 terminals. It failed both times. Beginners gain almost nothing, because they search for each key anyway. And in our own test, an alphabetical keyboard doubles the pairs of letters that one finger has to type alone.
description: 'Why keyboard letters are not in A to Z order: what happened when it was tried, what a 1982 study found, and what an ABC keyboard costs in our own test.'
category: layouts
sources:
  - title: Why Alphabetic Keyboards Are Not Easy to Use (Norman and Fisher, Human Factors, 1982)
    url: https://doi.org/10.1177/001872088202400502
    publisher: Human Factors
    accessed: 2026-12-24
  - title: Telic ABCD
    url: https://minitel.us/terminals/telic-abcd
    publisher: Minitel Research Lab
    accessed: 2026-12-24
  - title: On the Prehistory of QWERTY
    url: https://repository.kulib.kyoto-u.ac.jp/server/api/core/bitstreams/dc434be9-80cd-499b-a984-f9fa35954c3b/content
    publisher: Kyoto University
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - qwerty
  - same-finger-bigram
  - home-row-usage
  - touch-typing
related:
  - article:why-is-the-keyboard-qwerty
  - article:how-to-avoid-same-finger-bigrams
  - article:which-letters-belong-on-the-home-row
  - article:how-to-choose-a-keyboard-layout
keywords:
  - why are keyboards not in alphabetical order
  - alphabetical keyboard layout
  - abc keyboard
  - why are keyboard letters mixed up
pages:
  - lab-compare
---

It seems obvious. Everyone knows the alphabet, so a keyboard that follows it should need no learning. People had
the same idea in the 1860s, and again in the 1980s. Here is what happened, and what we found when we tried it.

## Were keyboards ever in alphabetical order?

Yes, twice at least.

- **The first typewriters.** The machine Christopher Latham Sholes and his partners shipped in 1868 had 28 keys in
  alphabetical order. The letters then moved for years, until they reached
  [the QWERTY we know](article:why-is-the-keyboard-qwerty).
- **The Minitel.** France gave homes a small terminal in the 1980s. The first 110,000 units from one of its makers,
  Telic Alcatel, had an alphabetical keyboard. People who had never typed did as well as on AZERTY, no better.
  People used to AZERTY struggled. The next series went back to AZERTY.

## Isn't it easier for beginners?

Less than you would think. Donald Norman and Diane Fisher tested it and published the results in 1982. Alphabetical
keyboards did worse than QWERTY, and worse than letters placed at random.

Knowing the alphabet does not tell you where a letter is. To find P, you must work out how far it comes after M, and
on which row that falls. Looking for it with your eyes is just as fast. So a beginner has nothing to gain, and
someone who has already seen a QWERTY keyboard has something to lose.

## What happens once you know the keyboard?

This is what we could measure. We took a US keyboard and put its letters in order, leaving everything else in
place.

::figure{name="alphabet" layout="qwerty"}

Then we typed a million sentences of English Wikipedia on both.

| Measure                           | Alphabetical                                  | QWERTY                                               |
| --------------------------------- | --------------------------------------------- | ---------------------------------------------------- |
| Pairs of keys typed by one finger | {{data:alphabet.en_wikipedia_1m.sfb}}         | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}         |
| Presses on the home row           | {{data:alphabet.en_wikipedia_1m.home_row}}    | {{data:analysis.qwerty.home_row.en_wikipedia_1m}}    |
| Pairs of keys that change hands   | {{data:alphabet.en_wikipedia_1m.hand_change}} | {{data:analysis.qwerty.hand_change.en_wikipedia_1m}} |

The first line is the problem. One finger types two keys in a row about twice as often as on QWERTY, and those are
the [slowest pairs](article:how-to-avoid-same-finger-bigrams) for a trained typist. The alphabet puts D, E, N
and O under the same index finger, with no regard for how often they meet. The most frequent of these pairs are
{{data:alphabet_pairs.en_wikipedia_1m.pair_1}}, {{data:alphabet_pairs.en_wikipedia_1m.pair_2}} and
{{data:alphabet_pairs.en_wikipedia_1m.pair_3}}: they are everywhere in English.

The second line is a small surprise in its favor. N, O, R and S happen to fall on the home row, so an alphabetical
keyboard uses it more than QWERTY does.

## So is QWERTY the better order?

Between the two, yes. But neither was designed for typing with ten fingers, and layouts that were do far better on
every line of this table. Dvorak keeps {{data:analysis.dvorak.home_row.en_wikipedia_1m}} of the presses on the home
row, and one finger types only {{data:analysis.dvorak.sfb.en_wikipedia_1m}} of the pairs.

If you know no layout at all, learning QWERTY remains the practical choice: it is the one you will find everywhere.
If you want something better, [choose a layout](article:how-to-choose-a-keyboard-layout) made for your language, not
for the alphabet song. The [Comparer](page:lab-compare) puts any two of them side by side.
