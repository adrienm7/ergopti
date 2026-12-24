---
type: post
slug: dead-keys-1dfh-and-direct-accents
locale: en
title: Dead keys, 1DFH and direct accents for French
summary: French layouts reach é, è, à, ê and ç in three main ways. BÉPO and Optimot mix direct keys with dead keys and AltGr. Ergo-L uses one dead key for all accents so every letter stays one key from home. Ergopti gives the accents their own keys. Each choice costs something different.
description: How BÉPO, Optimot, Ergo-L and Ergopti reach French accents, and what dead keys, AltGr and direct keys cost in presses, same-finger moves and learning.
related_terms:
  - dead-key
  - altgr
  - compose-key
  - shift-level
  - compact-keyboard
  - same-finger-bigram
related:
  - post:what-french-needs-from-a-layout
  - post:the-afnor-2019-azerty-standard
  - article:how-to-type-french-on-a-keyboard
  - article:how-to-choose-a-keyboard-layout
  - post:how-we-measure-sfb
keywords:
  - dead keys french keyboard
  - what is 1dfh keyboard layout
  - ergo-l dead key
  - bepo dead keys altgr
  - direct accents keyboard layout
pages:
  - ergopti
  - lab-compare
history:
  - path: packages/layout/layouts/docs/research/blog-ideas.md
    text: 'Dead keys, 1DFH and direct accents: three answers to one problem'
sources:
  - title: Présentation (bépo wiki)
    url: https://bepo.fr/wiki/Pr%C3%A9sentation
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Touches mortes (bépo wiki)
    url: https://bepo.fr/wiki/Touches_mortes
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Optimot, caractères et touches mortes
    url: https://optimot.fr/touches-mortes.html
    publisher: Optimot
    accessed: 2026-12-22
  - title: Optimot ISO layout file (KLAnext format)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/platforms/web/kla_iso/others/optimot.fr.iso.json
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergo-L home page
    url: https://ergol.org/
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Présentation (Ergo-L)
    url: https://ergol.org/presentation/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Glossaire (Ergo-L)
    url: https://ergol.org/ressources/glossaire/
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Ergo-L layout source (keymaps/fr/ergol.toml)
    url: https://raw.githubusercontent.com/Nuclear-Squid/ergol/main/keymaps/fr/ergol.toml
    publisher: Ergo-L
    accessed: 2026-12-22
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti layout source (ergopti.toml)
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: xkeyboard-config symbols/fr (variants bepo and bepo_afnor)
    url: https://gitlab.freedesktop.org/xkeyboard-config/xkeyboard-config/-/raw/master/symbols/fr
    publisher: freedesktop.org
    accessed: 2026-12-22
  - title: Compose key (Wikipedia, secondary)
    url: https://en.wikipedia.org/wiki/Compose_key
    publisher: Wikipedia
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

A French typist needs é, è, à, ê and ç many times a day. A keyboard has only
so many keys near the fingers. French layouts solve this in three main ways:
direct keys, a modifier such as AltGr, or a dead key pressed before the
letter. None of them is free. Here is what each one costs in key presses,
same-finger moves and learning.

## Three tools for one problem

- A **direct key** types the accented letter in one press. It is the
  simplest, but it takes a key position for itself.
- An **[AltGr](term:altgr) layer** puts the letter on a key you already have,
  typed while the right thumb holds AltGr. It costs a held key, not an extra
  press.
- A **[dead key](term:dead-key)** types nothing by itself. It changes the next
  key: press the circumflex dead key, then `e`, and you get ê. It costs one
  extra press per accented letter, but one dead key can serve many letters.

A [Compose key](term:compose-key) is a cousin of the dead key: you type a
short sequence, like Compose, `'`, `e`. It comes from the operating system or an
add-on tool more than from the layout: it is most used on Linux
([Wikipedia](https://en.wikipedia.org/wiki/Compose_key)).

::demo{name="dead-key-demo"}

## BÉPO: direct keys first, dead keys for the rest

BÉPO puts the frequent accented letters on their own keys: é, è, à and ê, with
ç on its own key too. For everything else it has a large set of dead keys. The
circumflex is the only direct one. Many more sit on AltGr and AltGr+Shift,
and some are reached by pressing a dead key twice
([Touches mortes](https://bepo.fr/wiki/Touches_mortes)).

Its designers explain why AltGr comes before dead keys for many characters:
AltGr exists on every keyboard, it is pressed by the strong right thumb, and
unlike a dead key it adds no extra keystroke
([bépo presentation](https://bepo.fr/wiki/Pr%C3%A9sentation)). So BÉPO
reaches œ as AltGr + o and ù as AltGr + u.

## Optimot: one dead key with several tables

[Optimot](term:optimot) keeps é, è and à on direct keys and gives ç its own
key on ISO boards. Its central idea is the `^` key. Pressed once, it opens a
table with the circumflex letters, Spanish ñ ¿ ¡, programming symbols and
superscript digits. Pressed twice, it opens the diaeresis table, with letters
such as å æ œ ø ß. The circumflex is the only dead key that needs no Alt; the
others sit behind AltGr (Option on a Mac)
([Optimot, touches mortes](https://optimot.fr/touches-mortes.html)).

The double press is a neat trick. One key position gives two families of
characters, and the rarer family costs one more press.

## Ergo-L: one dead key, every letter one key from home

[Ergo-L](term:ergo-l) takes the opposite road. Its authors set a rule they
call **1DFH**: no finger moves more than one key from its home position. With
only six columns per hand and letters inside a three-by-ten block, there is
no room for direct accented letters. So every French accent comes from one
dead key, ★
([Ergo-L presentation](https://ergol.org/presentation/)):

- ★ then a letter gives à, è, ù, ç or œ;
- ★ then s gives é (the key left of e);
- ★ on the inner and upper keys gives the circumflex letters;
- ★ twice is a dead diaeresis, and ★ then Space gives the typographic
  apostrophe.

The site states the cost openly: 2.5% to 4.0% more keystrokes for a French
text, which its authors judge negligible for the comfort gained. The gain is
a layout that fits boards from very compact to full size. They also placed ★
on the hand opposite E, A and C, the letters most often accented in French.
That way the dead key and the letter alternate hands instead of landing on
one finger.

## Ergopti: the accents get their own keys

[Ergopti](page:ergopti) gives é, è, à and ê their own keys on the base layer,
and ç sits on AltGr + c, next to its base letter. Two dead keys, `^` and `¨`,
sit in a seventh right column for the rarer accents.

The cost is space. Ergopti's own self-criticism page says it plainly: the
layout is not 1DFH. With the French accented letters in direct access, there
are too many keys to place for the space available, so 1DFH is impossible.
The page adds that Ergo-L is 1DFH "at the price of a dead key" for the
accents, which means more presses for accented words. Ergopti is therefore
not a good fit for very [compact keyboards](term:compact-keyboard).

## What each choice costs

| Approach                            | Presses for é                | Same-finger risk                                                | Learning                       |
| ----------------------------------- | ---------------------------- | --------------------------------------------------------------- | ------------------------------ |
| Direct key (BÉPO, Optimot, Ergopti) | 1                            | Like any letter: depends on placement                           | One more key to learn          |
| AltGr (œ on BÉPO, ç on Ergopti)     | 1, AltGr held                | Low: the thumb holds AltGr                                      | Mnemonic if on the base letter |
| One dead key (Ergo-L ★)             | 2                            | Dead key then letter could share a finger, so placement matters | One rule for all accents       |
| Multi-table dead key (Optimot `^`)  | 2, or 3 for the second table | Same as above                                                   | Tables to learn                |

Dead keys also change the counts an analyzer makes. The Ergo-L glossary
notes that the same-key rate can rise with dead-key use
([Ergo-L glossary](https://ergol.org/ressources/glossaire/)): pressing ★ twice
is a key repeat. A fair analyzer must count the dead-key press as a real
press, or it will flatter dead-key layouts.

Our analyzer does that: it types every dead key, Shift and AltGr press. Here
is what it measures on the French Wikipedia sample:

| Layout  | Dead-key presses                                         | AltGr held                                            | SFB                                           | Fits compact boards                                   |
| ------- | -------------------------------------------------------- | ----------------------------------------------------- | --------------------------------------------- | ----------------------------------------------------- |
| BÉPO    | {{data:analysis.bepo.dead_key_usage.fr_wikipedia_1m}}    | {{data:analysis.bepo.altgr_usage.fr_wikipedia_1m}}    | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}    | {{data:analysis.bepo.compact_fit.fr_wikipedia_1m}}    |
| Optimot | {{data:analysis.optimot.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.optimot.altgr_usage.fr_wikipedia_1m}} | {{data:analysis.optimot.sfb.fr_wikipedia_1m}} | {{data:analysis.optimot.compact_fit.fr_wikipedia_1m}} |
| Ergo-L  | {{data:analysis.ergol.dead_key_usage.fr_wikipedia_1m}}   | {{data:analysis.ergol.altgr_usage.fr_wikipedia_1m}}   | {{data:analysis.ergol.sfb.fr_wikipedia_1m}}   | {{data:analysis.ergol.compact_fit.fr_wikipedia_1m}}   |
| Ergopti | {{data:analysis.ergopti.dead_key_usage.fr_wikipedia_1m}} | {{data:analysis.ergopti.altgr_usage.fr_wikipedia_1m}} | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} | {{data:analysis.ergopti.compact_fit.fr_wikipedia_1m}} |

"Fits compact boards" is our `compact_fit` metric: the share of the text
still typed when the keys of smaller boards are missing. The numbers come
from our analyzer and our sample; Ergo-L's own figures come from its own
analyzer and corpus, and the two cannot be compared directly. How SFB is
counted here is in [How we measure SFB](post:how-we-measure-sfb).

## Which one fits you?

It depends on your keyboard and your texts:

1. **A full-size or ISO board, mostly French**: direct accents save presses on
   every accented word.
2. **A compact or split board with few keys**: one dead key keeps every letter
   close, as Ergo-L shows.
3. **Many languages or symbols**: multi-table dead keys, like Optimot's or
   BÉPO's, reach many characters from a few keys.

Try them on your own text in [Compare layouts in Ergopti Lab](page:lab-compare).

## What to keep in mind

- Direct keys cost space; AltGr costs a held thumb; dead keys cost one extra
  press per letter.
- BÉPO and Optimot combine direct keys with many dead keys. Ergo-L uses one
  dead key so that every letter stays one key from home (1DFH). Ergopti puts
  the accents on their own keys and is not 1DFH.
- Ergo-L's authors put their own cost at 2.5% to 4.0% more keystrokes in
  French.
- An analyzer must count dead-key presses, or its numbers favor dead keys.
