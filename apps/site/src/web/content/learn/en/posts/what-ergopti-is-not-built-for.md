---
type: post
slug: what-ergopti-is-not-built-for
locale: en
title: What Ergopti is not built for
summary: Ergopti uses every key of a standard keyboard, so it does not fit very compact boards and is not a 1DFH layout. It also keeps few dead keys and symbol layers, and it was tuned for French and English only, so other languages may be better served by other layouts.
description: The limits of the Ergopti keyboard layout, why it does not fit very compact keyboards, is not 1DFH, and is tuned only for French and English.
related_terms:
  - compact-keyboard
  - dead-key
  - shift-level
  - ergo-l
  - bepo
  - optimot
related:
  - post:ergopti-altgr-symbols-and-direct-numbers
  - post:ergopti-known-compromises-in-key-placement
  - article:how-to-choose-a-keyboard-layout
  - article:what-are-ortholinear-and-split-keyboards
keywords:
  - ergopti compact keyboard
  - 1dfh layout
  - ergopti other languages
  - ergopti vs ergo-l
pages:
  - ergopti
  - lab-compare
history:
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'Non compatible avec les claviers très compacts'
    removed: true
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'Manque de caractères'
    removed: true
sources:
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergo-L
    url: https://ergol.org
    publisher: Ergo-L
    accessed: 2026-12-21
  - title: Présentation (Ergo-L), definition of 1DFH
    url: https://ergol.org/presentation/
    publisher: Ergo-L
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

A layout made for one set of needs fits others less well. The Ergopti author listed two
kinds of limits on the self-criticism page of the former site: the keyboards it fits and
the languages it serves.

## Not made for very compact keyboards

Some keyboards have fewer keys, for example only six, or even five, columns
per hand. These are [compact keyboards](term:compact-keyboard). Ergopti was
designed to use every key of a standard keyboard: six columns on the left and
seven on the right.

The last column on the right holds only two [dead keys](term:dead-key), the
circumflex `◌̂` and the diaeresis `◌̈`, which are used far less often. A dead
key types nothing by itself and adds an accent to the next letter. These two
are typed directly on the seventh column. They can also be reached on the
Shift + AltGr layer: Shift + AltGr + Ê gives the circumflex, and
Shift + AltGr + T gives the diaeresis.

### Why Ergopti is not 1DFH

Still, Ergopti is not **1DFH** ("1u Distance From Home"): a layout where every
key is at most one key away from the resting position. In Ergopti, the
accented letters of French are typed directly. That makes a 1DFH layout
impossible: there are too many keys to place for the space available.

The [Ergo-L](https://ergol.org) layout, by contrast, is 1DFH, at the cost of a
dead key for accents. It means more keystrokes to write some words in this
kind of layout: to type an accented letter, you first press the dead key, then
the letter. Neither choice is free; each layout picks its own trade-off.

## Few extra characters, and only French and English

Ergopti has few dead keys and symbol layers. The layout does not claim to be
complete. It does not include every alphabet of European languages, as
[BÉPO](term:bepo) does, nor Cyrillic, phonetic writing or chess pieces, as
[Optimot](term:optimot) does. Those layers interest few users, and they take
very easy-to-reach spots for very rare use. The room this freed is described
in [Symbols on AltGr, digits without Shift](post:ergopti-altgr-symbols-and-direct-numbers).

Ergopti was also optimized for French and English. It was not designed for
other languages. So if you write in a language other than French and English,
Ergopti is probably not the best layout for you.
[How to choose a keyboard layout](article:how-to-choose-a-keyboard-layout)
can help you find one that fits.
