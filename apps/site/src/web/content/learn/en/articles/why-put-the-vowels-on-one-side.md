---
type: article
slug: why-put-the-vowels-on-one-side
locale: en
title: 'Hand alternation: why put all the vowels on one side?'
summary: Three out of four letter pairs in English join a vowel and a consonant. Give the vowels to one hand and the common consonants to the other, and the hands take turns almost by themselves. QWERTY splits its vowels, so words like "were" and "after" fall entirely on the left hand.
description: How a keyboard layout makes the hands take turns, why the vowels decide it, what is lost in exchange, and how to do it in a layout of your own.
category: layouts
sources:
  - title: Observations on Typing from 136 Million Keystrokes (Dhakal, Feit, Kristensson and Oulasvirta, CHI 2018)
    url: https://userinterfaces.aalto.fi/136Mkeystrokes/resources/chi-18-analysis.pdf
    publisher: Aalto University
    accessed: 2026-12-24
  - title: Keyboard design in the electronic era, p. 6:6 (rules for placing letters)
    url: https://www.maltron.com/uploads/6/1/2/5/61250099/lillian_kditee_006.pdf
    publisher: Lillian G. Malt, PIRA Eurotype Forum (hosted by Maltron)
    accessed: 2026-12-24
last_reviewed: 2026-12-24
related_terms:
  - alternation
  - roll
  - same-hand-run
  - hand-balance
  - bigram
related:
  - article:rolls-or-alternation
  - article:how-to-avoid-same-finger-bigrams
  - article:column-composition
  - article:what-is-keyboard-layout-optimization
keywords:
  - hand alternation keyboard
  - vowels on one side keyboard layout
  - why are vowels on the left in Dvorak
  - design a keyboard layout
pages:
  - lab-compare
  - lab-optimise
---

Type "were" on QWERTY. W, E and R sit side by side under the left hand, and the right hand has nothing
to do. On Dvorak the same word goes right, left, right, left. That is
[hand alternation](term:alternation), and nearly all of it comes from one decision: where the vowels
go.

## Is it faster to alternate hands?

A little, for most people. While one hand presses a key, the other can already move to the next one. In
studies of typewriter users, pairs typed by two hands were 30 to 60 ms faster than pairs typed by one.
A 2018 study of 136 million keystrokes still finds a gain on modern keyboards, but of only 5 to 20 ms.
For slow typists it is the other way round: alternating costs them time.

So two fingers of one hand can come close, and [rolls or alternation](article:rolls-or-alternation) is
still an open debate. Long runs on one hand have fewer friends. Lillian Malt, who argued for same-hand
sequences in 1977, advised avoiding the long ones.

## Why do the vowels matter so much?

Because languages mix their letters in a regular way. In a million sentences of English Wikipedia,
{{data:letter_pairs.en_wikipedia_1m.mixed}} of the pairs of different letters join a vowel and a
consonant. Put the two families under different hands and you alternate three times out of four,
without looking at a single word.

QWERTY does not do that. A and E are on the left, the others on the right.

::figure{name="vowels" layout="qwerty"}

Dvorak gathers them all under the left hand.

::figure{name="vowels" layout="dvorak"}

## How do the layouts compare?

| Layout  | Hand changes                                          | Words typed with one hand                       | Same finger                                   |
| ------- | ----------------------------------------------------- | ----------------------------------------------- | --------------------------------------------- |
| QWERTY  | {{data:analysis.qwerty.hand_change.en_wikipedia_1m}}  | {{data:one_hand.qwerty.en_wikipedia_1m.share}}  | {{data:analysis.qwerty.sfb.en_wikipedia_1m}}  |
| Colemak | {{data:analysis.colemak.hand_change.en_wikipedia_1m}} | {{data:one_hand.colemak.en_wikipedia_1m.share}} | {{data:analysis.colemak.sfb.en_wikipedia_1m}} |
| Ergopti | {{data:analysis.ergopti.hand_change.en_wikipedia_1m}} | {{data:one_hand.ergopti.en_wikipedia_1m.share}} | {{data:analysis.ergopti.sfb.en_wikipedia_1m}} |
| Dvorak  | {{data:analysis.dvorak.hand_change.en_wikipedia_1m}}  | {{data:one_hand.dvorak.en_wikipedia_1m.share}}  | {{data:analysis.dvorak.sfb.en_wikipedia_1m}}  |

The third column looks at the thousand most common words, from four letters up. On QWERTY it holds
"{{data:one_hand.qwerty.en_wikipedia_1m.word_1}}", "{{data:one_hand.qwerty.en_wikipedia_1m.word_2}}",
"{{data:one_hand.qwerty.en_wikipedia_1m.word_3}}" and
"{{data:one_hand.qwerty.en_wikipedia_1m.word_4}}". On Dvorak only
"{{data:one_hand.dvorak.en_wikipedia_1m.word_1}}" is left.

Colemak keeps A away from the other vowels. It alternates less than Dvorak and rolls more, and it has
the fewest [same-finger pairs](article:how-to-avoid-same-finger-bigrams) of the four. Alternation is one
goal among several, not a ranking.

## Can one exchange fix QWERTY?

Partly, and it teaches a lesson. We tried all 325 ways of exchanging two letters of QWERTY. The one that
alternates most is E with M: hand changes rise from
{{data:analysis.qwerty.hand_change.en_wikipedia_1m}} to
{{data:exchange.em.qwerty.en_wikipedia_1m.hand_change}}. But same-finger pairs get worse, from
{{data:analysis.qwerty.sfb.en_wikipedia_1m}} to {{data:exchange.em.qwerty.en_wikipedia_1m.sfb}}.

E with L alternates almost as much, at {{data:exchange.el.qwerty.en_wikipedia_1m.hand_change}}, and
brings same-finger pairs down to {{data:exchange.el.qwerty.en_wikipedia_1m.sfb}}. Follow a single number
and you pick the wrong exchange.

## What do you lose by gathering the vowels?

- **Consonants that follow each other stay on one hand.** They make up
  {{data:letter_pairs.en_wikipedia_1m.consonants}} of the pairs: TH alone is everywhere, then ND, ST and
  NT. Give them different fingers, neighbors if possible, and they become [rolls](term:roll).
- **Pairs of vowels do too**, but English has fewer of them,
  {{data:letter_pairs.en_wikipedia_1m.vowels}}. Keep IO, EA and OU off a single finger.
- **You roll less**, since a roll needs two keys on one hand.
- **Neighboring vowels may be easier to confuse.** Malt thought so, quoting a count where
  nearly half of the errors involved vowels, and advised against putting them on adjacent keys.
- **One hand may work more.** The [gap between the hands](term:hand-balance) is
  {{data:analysis.dvorak.hand_imbalance.en_wikipedia_1m}} on Dvorak and
  {{data:analysis.colemak.hand_imbalance.en_wikipedia_1m}} on Colemak.

## How do you do it in your own layout?

1. **Pick the hand of the vowels.** On the left they take the place of Ctrl+C and Ctrl+V, so
   [decide about shortcuts](article:keeping-shortcuts-on-the-left) at the same time.
2. **Spread A, E, I, O and U over at least four fingers**, and separate the vowels that often meet.
3. **Put T, N, S, H and R on the other hand**, one finger each if you can.
4. **Fill the vowel hand with rare consonants.**
5. **Check the other measures** before you settle, in the [Comparer](page:lab-compare).

The [Optimizer](page:lab-optimise) can also run this search for you, weighing every measure at once.

## Should you aim for perfect alternation?

You cannot have it: a quarter of the pairs join two vowels or two consonants. The two layouts in the
table that gather their vowels both land near 70% of hand changes. What tells them apart is what they
do with the remaining pairs.
