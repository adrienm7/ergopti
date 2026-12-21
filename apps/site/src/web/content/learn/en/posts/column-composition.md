---
type: post
slug: column-composition
locale: en
title: 'Column composition: designing by finger, not by key'
summary: Instead of placing letters one key at a time, some designers first choose which letters share a finger. The cost of a finger's column is the sum of its letter pairs' same-finger counts. Recurva and Gallium were built this way in English. French pairs such as ou, ai and é with e would give very different columns.
description: How Recurva and Gallium choose which letters share a finger from pair SFB and skipgram tables, and what the same table looks like on a French corpus.
related_terms:
  - same-finger-bigram
  - same-finger-skipgram
  - bigram
  - skipgram
  - corpus
  - finger-load
related:
  - post:generated-or-hand-made-layouts
  - post:same-finger-skipgrams-after-sfb
  - post:why-ergopti-puts-e-where-it-is
  - post:what-french-needs-from-a-layout
keywords:
  - keyboard layout column composition
  - which letters share a finger
  - recurva keyboard layout
  - sfb pair table
  - french keyboard layout same finger pairs
pages:
  - lab-compare
  - lab-optimise
history:
  - path: docs/research/layouts/blog-ideas.md
    text: 'Column composition: designing by finger instead of by key'
  - path: docs/research/layouts/recurva.md
    text: Recurva shows column composition as a design method.
sources:
  - title: Recurva README
    url: https://raw.githubusercontent.com/GalileoBlues/Recurva/main/README.md
    publisher: GalileoBlues/Recurva
    accessed: 2026-12-21
  - title: Gallium README
    url: https://raw.githubusercontent.com/GalileoBlues/Gallium/main/README.md
    publisher: GalileoBlues/Gallium
    accessed: 2026-12-21
  - title: Semimak
    url: https://www.semilin.dev/blog/semimak
    publisher: semi (semilin)
    accessed: 2026-12-21
  - title: Oxey's Layout Playground
    url: https://o-x-e-y.github.io/layouts/playground/index.html
    publisher: Oxey
    accessed: 2026-12-21
  - title: Informations sur la disposition Ergopti (autocritiques)
    url: https://ergopti.fr/ergopti/informations
    publisher: Ergopti
    accessed: 2026-12-21
  - title: Layout analysis engine (Model, Built-in corpora)
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/layout-analysis.md
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Most people imagine layout design as putting the right letter on the right key.
Some designers start one step earlier. They ask which letters can share a
finger without bumping into each other, and only then decide the rows. That
idea is called column composition. This post shows how Recurva and Gallium use
it in English, and what the same table looks like for French.

## A finger is a set of letters

Each finger types a fixed group of keys. The left ring finger on a 30-key
layout has three: top, home and bottom. Whatever three letters you put there,
they form that finger's **column**.

A [same-finger bigram](term:same-finger-bigram) happens when two different keys
of one finger come in a row. So the column's same-finger cost does not depend
on which letter is on top and which is at the bottom. It only depends on which
letters are together. For a column holding `r` and `l`, the cost is how often
`rl` and `lr` appear in the [corpus](term:corpus). Add a third letter, and you
add its two pairs with each of the others.

The same holds for [same-finger skipgrams](term:same-finger-skipgram): pairs
with one key between them, like `r_l` in "real". The post on
[skipgrams after SFB](post:same-finger-skipgrams-after-sfb) explains why
designers started counting them.

So a whole column can be scored from a small table: for each pair of letters,
how often they meet as a [bigram](term:bigram) and as a
[skipgram](term:skipgram), in either order. That table is what Recurva's README
publishes.

## Recurva: worse pairs, better whole

Recurva is an English 30-key layout by GalileoBlues, who also designed Gallium.
Its README states a narrow goal: the best same-finger bigram and skipgram
figures that are still usable, with roughly equal hand balance. It says all its
statistics use the "Shai corpus".

The README opens with a pair table for the letter `L`:

```text
SFBs:  rl + lr   hl + lh   nl + ln
SFS:   rl + lr   hl + lh   nl + ln
```

Each cell is the share of that pair in both orders. In the README's figures,
`hl` looks better than `rl` on both lines. Taken alone, you would put `H` with
`L`. But the README warns that "compositionally this is rarely true", because
`R` is a much more "un-agreeable" letter than `H`. `R`'s natural partners make
many skipgrams, so `R` usually ends up alone on the pinky, or paired with `L`.
And `L` is hard too: the README says it pairs well only with `R`, `H`, `N` and
`M`.

This is the core of column composition. You are not choosing the best partner
for one letter. You are splitting the whole alphabet into eight finger groups at
once, and a "good" pair can leave another letter with nowhere to go.

### The drafts that led to Recurva

The README tells the search as a story, with each draft's figures:

1. **Ruthenium**, made with Graphite's author, put `R` on the pinky with an
   `LHM` column. In the designer's words, it "doesn't really accomplish
   anything significant", but it pointed the way.
2. **Tungsten, Argon, Sulfur and Cobalt** combined `RN` and `LHM` columns with
   Semimak-style vowels. They came close to Semimak but never beat it.
3. **Pycnantha** tried Whorf-style vowels instead.
4. **Recurva** was found "accidently while exploring different composition's
   on Oxey's Layout Playground", a site where you swap letters and watch the
   statistics change.

The final columns are `RN` and `LHM`, where Whorf and Semimak use `RL` and
`HNB`. The README calls `H` as the vowel-hand index letter "the main
innovation", and says it "can only be done by mutating the `RL, HNB` columns
into `RN, LHM`". The last step was a small three-letter shuffle: `Y` leaves the
`C` index column, `B` goes into it, and `K` moves into the `T` column, because
`K` made SFBs with `H` that could not be avoided anywhere else.

The README is also open about the price. Recurva beats Semimak "on almost all
fronts except for usage of less domininant fingers": the weaker fingers work
more. Columns are cheap to compare; finger strength is a separate question,
treated in [finger strength weights](post:finger-strength-weights).

## Gallium: columns without a write-up

Gallium, the same designer's earlier layout, gives fewer numbers. Its README
names no analyser and no corpus. But the method is visible in its choices. It
puts `H` as "the root vowel hand index letter" to change roll and alternation
balance. The left ring finger holds `R` and `L` together. Its later swaps,
like `X` with `Q` because `QX` "never occurs", are column reasoning in
miniature: two letters that never meet can share a finger for free.

## Why the index is special

The index finger covers two columns, so six keys on a 30-key layout. Every
pair among its letters can make an SFB. That is why designers are careful with
very common letters there.

[Ergopti](page:ergopti) gives a clear French example. Its designer explains on
the site why `E` is on the middle finger, not the index, unlike bépo. If `E`
were on the index, the six keys of that finger could each make an SFB with it,
and `E` combines with almost every letter. `U` combines with few letters, so it
is a much safer partner on that finger. The post on
[where Ergopti puts E](post:why-ergopti-puts-e-where-it-is) tells the whole
story. It is column composition, written in plain words.

## What would French columns look like?

The English tables do not carry over. French has its own frequent vowel pairs,
`qu` is almost always together, and accented letters are extra letters that
need a column too. The post on
[what French needs from a layout](post:what-french-needs-from-a-layout) covers
the wider picture.

Here is the same kind of table, measured by our analyser on the French
Wikipedia corpus (one million sentences from the Leipzig collection, shipped
with Ergopti Lab). Each share counts both orders of the pair, letters
case-folded, accents kept:

| Pair     | Bigram share (both orders)                            | Skipgram share (both orders)                            |
| -------- | ----------------------------------------------------- | ------------------------------------------------------- |
| `q`, `u` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.q_u}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.q_u}} |
| `o`, `u` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.o_u}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.o_u}} |
| `a`, `i` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.a_i}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.a_i}} |
| `i`, `e` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.i_e}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.i_e}} |
| `e`, `u` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.e_u}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.e_u}} |
| `e`, `é` | {{data:corpus.fr_wikipedia_1m.pair_bigram_share.e_é}} | {{data:corpus.fr_wikipedia_1m.pair_skipgram_share.e_é}} |

And Recurva's English pairs on the English Wikipedia corpus, measured the same
way:

| Pair     | Bigram share (both orders)                            | Skipgram share (both orders)                            |
| -------- | ----------------------------------------------------- | ------------------------------------------------------- |
| `r`, `l` | {{data:corpus.en_wikipedia_1m.pair_bigram_share.r_l}} | {{data:corpus.en_wikipedia_1m.pair_skipgram_share.r_l}} |
| `h`, `l` | {{data:corpus.en_wikipedia_1m.pair_bigram_share.h_l}} | {{data:corpus.en_wikipedia_1m.pair_skipgram_share.h_l}} |
| `n`, `l` | {{data:corpus.en_wikipedia_1m.pair_bigram_share.n_l}} | {{data:corpus.en_wikipedia_1m.pair_skipgram_share.n_l}} |
| `r`, `n` | {{data:corpus.en_wikipedia_1m.pair_bigram_share.r_n}} | {{data:corpus.en_wikipedia_1m.pair_skipgram_share.r_n}} |

Do not compare these values with Recurva's own figures. Its corpus is Shai,
ours is Wikipedia, and its README does not name the tool that counted them.
Different tools also divide by different totals. Only the order of the pairs
within one table means something.

Reading the French table, a few things follow from the definitions alone:

- **`q` and `u` should almost never share a finger.** In French, `q` is nearly
  always followed by `u`, so that pair alone would make most `q` presses an SFB.
- **Vowel pairs are the real puzzle.** Many layouts group the vowels on one
  hand, so some vowels must share a finger. French `ou`, `ai` and `ie` are
  common pairs, and the table shows what each would cost on one finger.
- **`é` is a letter, not a decoration.** It sits next to `e` in words such as
  "créée", so `e` and `é` on one finger is a column choice with a real cost.

We are not drawing a finished French layout here. The table gives the
ingredients. You can count your own pairs on any text with the analyser's
counter:

::demo{name="ngram-counter"}

## What to take away

- A finger's same-finger cost is the sum of its letter pairs. That makes
  columns easy to score and compare.
- The best partner for one letter is not always the best choice for the whole
  layout, as Recurva's `RN` and `LHM` show.
- Pair tables depend on the corpus and the language. English columns are not
  French columns.
- Columns say nothing about finger strength or rows. Those need other checks.

The [Comparer in Ergopti Lab](page:lab-compare) shows the same-finger pairs of
any layout on the built-in corpora, and the
[Optimiser](page:lab-optimise) can search column choices for a French or
English corpus.
