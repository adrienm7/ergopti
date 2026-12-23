---
type: post
slug: ergopti-remaining-same-finger-bigrams
locale: en
title: The same-finger bigrams Ergopti still has
summary: Plain Ergopti still has a few same-finger pairs, and its author names them. CT is the least bad unavoidable one for C, PT is in the word "optimized" itself, and EO and OE, absent from French, are fairly common in English. Ergopti+ solves all of them.
description: The same-finger bigrams the Ergopti layout keeps, CT, PT, EO and OE, why they were accepted, and how Ergopti+ removes them.
related_terms:
  - same-finger-bigram
  - bigram
  - home-row
  - repeat-key
related:
  - post:how-we-measure-sfb
  - post:what-ergopti-plus-adds
  - post:ergopti-known-compromises-in-key-placement
  - post:why-ergopti-puts-e-where-it-is
keywords:
  - ergopti sfb
  - same finger bigrams ergopti
  - ergopti ct sfb
pages:
  - ergopti
  - ergopti-benchmarks
history:
  - path: apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    text: 'Quelques <SFB />s restants'
sources:
  - title: Autocritiques (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/autocritiques.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A [same-finger bigram](term:same-finger-bigram) (SFB) is two keys in a row
typed by the same finger. Every layout has some; the question is which ones.
The Ergopti author lists the ones plain Ergopti keeps. How they are counted is
explained in [How we measure SFB](post:how-we-measure-sfb), and the measured
share is {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} on the French Wikipedia
sample and {{data:analysis.ergopti.sfb.en_wikipedia_1m}} on the English one.

## CT, the least bad choice for C

CT causes many SFBs. But C has to make an SFB with one of the four consonants
of the right [home row](term:home-row) anyway: there is no way around it. CT
is one of the least bad options. By how often they appear, the four pairs rank
**NC > CR > CT > SC**.

## PT, in the word "optimized" {#pt-in-the-word-optimised}

PT is also typed with one finger. As the author puts it, it is sad to think
that for someone using an o**pt**imised layout, typing that very word is not.

## EO and OE in English

EO and OE do not exist in French. They are fairly common in English, though,
as in _people_ and _does_.

## Ergopti+ removes them

All of these SFBs are solved by [Ergopti+](post:what-ergopti-plus-adds),
including rarer ones not listed here. Its ★ repeat key and its comma key are
what make that possible.
