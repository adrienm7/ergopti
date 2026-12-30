---
type: layout
slug: ergopti
locale: en
title: 'Ergopti: origin, idea, strengths and weaknesses'
layout: Ergopti
made_for: [fr, en]
summary: Ergopti is a free keyboard layout for French, English and code, made public in 2024 by Adrien Moyaux, who also makes this site. Vowels sit under the left hand, and digits and accented letters have their own keys.
description: Where the Ergopti layout comes from, how its letters were placed, what it does well, and the weak points its own author lists. By the maker of this site.
related_terms: [ergopti, optimot, roll, symbol-layer]
related:
  [
    article:how-ergopti-began,
    article:ergopti-known-compromises-in-key-placement,
    article:what-ergopti-is-not-built-for
  ]
sources:
  - title: Informations sur la disposition Ergopti
    url: https://ergopti.fr/ergopti/informations
    publisher: ergopti.fr
    accessed: 2026-12-21
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Changelog (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/changelog.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti layout metadata
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/ergopti/meta.toml
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Ergopti layout source
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml
    publisher: Ergopti repository
    accessed: 2026-12-21
measured: ergopti
last_reviewed: 2026-12-23
---

## Where it comes from

This site is made by the author of Ergopti, Adrien Moyaux. This page is
therefore not a neutral review.

After many years on [Bépo](term:bepo), its author discovered
[Optimot](term:optimot) in early 2022 and began to modify it. The first
versions, called Optim7, came directly from Optimot. The layout then went its
own way, and version 1.1 was made public in October 2024.

## The idea

The stated priority is to have few letters in a row on the same finger, and many
[rolls](term:roll). A roll is a run of letters typed by neighboring fingers of
one hand. The hands should still take turns, so the vowels go to the left hand
and most consonants to the right.

The right hand rests on `S`, `N`, `T` and `R`, because `NT` is very frequent and
becomes a roll. `E` is under the middle finger, not the index finger, which
already has six keys to cover. Digits and accented letters are typed directly.

## What it does well

- Digits need no Shift, and `É`, `È`, `À` and `Ê` have their own keys.
- All programming symbols are on the three letter rows, with AltGr held down.
- Its author finds the English pairs `TH` and `SH` more comfortable since 2025,
  when two rows of the right hand were swapped.
- It is free, under the MIT license.

## What it costs

- It needs a full-size keyboard: very small ones lack the keys it uses. `Q` and
  `Z` stretch the right little finger, and `K` is far away.
- Some pairs still fall on one finger: `CT` and `PT`, and `EO` in English. Only
  the extended version, which needs extra software, removes them.
- The letters of Ctrl+C and Ctrl+V leave the left hand. The shortcuts are
  repeated on accented vowels.
- Some choices rest on its author's own feel. The place of `C` since 2025 scores
  slightly worse in analyzers.
