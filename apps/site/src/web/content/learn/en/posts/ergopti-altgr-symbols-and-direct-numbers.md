---
type: post
slug: ergopti-altgr-symbols-and-direct-numbers
locale: en
title: "Ergopti's symbols on AltGr and digits without Shift"
summary: Ergopti puts all its symbols on the AltGr layer, on the three main letter rows, so brackets, quotes and math signs sit under your fingers. It dropped most of the rare characters and dead keys of BÉPO and Optimot to make room, and its digits are typed without Shift.
description: Why the Ergopti layout keeps few dead keys, puts every symbol on the AltGr layer and types digits without Shift, unlike BÉPO and Optimot.
related_terms:
  - altgr
  - layer
  - symbol-layer
  - dead-key
  - shift-level
  - bepo
  - optimot
related:
  - post:how-ergopti-began
  - post:what-ergopti-is-not-built-for
  - article:what-are-keyboard-layers
  - article:how-to-type-french-on-a-keyboard
keywords:
  - ergopti altgr layer
  - keyboard layout numbers without shift
  - bepo numbers shift
  - symbols on altgr layer
pages:
  - ergopti
  - lab-try
history:
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'Simplification et utilisation de la couche'
    removed: true
sources:
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Disposition de clavier bépo
    url: https://bepo.fr/
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Optimot
    url: https://optimot.fr/
    publisher: Optimot
    accessed: 2026-12-21
  - title: AltGr key (Wikipedia, secondary)
    url: https://en.wikipedia.org/wiki/AltGr_key
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: Dead key (Wikipedia, secondary)
    url: https://en.wikipedia.org/wiki/Dead_key
    publisher: Wikipedia
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

On many French layouts, you reach for the top row and hold Shift to type a
digit, and stretch even further for a bracket. Ergopti does it another way.
This post explains the choice as the Ergopti site describes it.

## Fewer rare characters, more room for symbols

Ergopti makes heavy use of the [AltGr](term:altgr) layer: the characters you
get by holding the AltGr key, to the right of the space bar. This layer
sharply cuts the distance to many keys.

The author had no need for all the rare characters and
[dead keys](term:dead-key) of [BÉPO](term:bepo) or [Optimot](term:optimot).
A dead key types nothing by itself and changes the next key, for example to
add an accent. Most of them were removed, keeping only the essentials.

That simplification freed many excellent spots on the AltGr layer, with
enough room for every symbol. You no longer stretch to the digit row to type
brackets, quotes or math operators. All these symbols now sit under your
fingers, on the three main rows of the keyboard. This is a
[symbol layer](term:symbol-layer) built into the layout itself.

## Digits without Shift

The digits, for their part, are typed without Shift. In daily use this is a
very welcome change. Wanting the digits this way was one of the reasons the
author first moved away from Optimot (see
[How Ergopti began](post:how-ergopti-began)).

Once the digits are typed without Shift, you notice the huge gain in comfort,
and you wonder why you did not have it sooner. Yet even BÉPO, already far more
optimized than AZERTY, does not offer it, and neither does Optimot.

Outside French layouts, most alternative layouts type digits without Shift,
such as Dvorak, Colemak and Neo. Even US QWERTY does, which the author finds
ironic for one of the least optimized layouts in the world.

## How do you remember where the symbols are?

Many symbols sit where a letter or a shape recalls them:

- **By their name:** `#` is on `H` for hashtag, `&` on `M` for ampersand, `+` on `P`
  for plus and `|` on `V` for vertical bar. `=` is on `L`, the last letter of the French
  "égal".
- **By their look:** `*` is on `X`, close to a multiplication sign. `/`, `` ` `` and `^`
  are on `É`, `È` and `Ê`, whose accents they resemble.
- **In pairs, side by side:** `<` and `>` are on `A` and `I`, `{` and `}` on `E` and
  `U`, `(` and `)` on `S` and `N`, `[` and `]` on `T` and `R`. These four pairs are all
  on the home row.

A few dead keys follow the same idea, with Shift and AltGr: `E` gives exponents, `T` the
diaeresis ("tréma" in French), and `R` the letters of number sets, such as ℝ.

## The trade-off

Keeping few dead keys and symbol layers has a cost: Ergopti does not try to
cover every language or every special character. That limit is discussed in
[What Ergopti is not built for](post:what-ergopti-is-not-built-for).

You can type on Ergopti in your browser, AltGr layer included, in
[Try a layout in Ergopti Lab](page:lab-try).
