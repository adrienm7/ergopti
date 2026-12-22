---
type: post
slug: how-ergopti-began
locale: en
title: How Ergopti began, from BÉPO and Optimot to a layout of its own
summary: Ergopti started in early 2022. Its author, a long-time BÉPO user, found Optimot and chose to build his own layout instead of learning one more. It began as Optim7, a set of Optimot variants, then grew apart, mainly to get more rolls on the home row.
description: The origins of the Ergopti keyboard layout, in its author's words, from BÉPO and Optimot to the Optim7 variants and the final layout.
related_terms:
  - bepo
  - optimot
  - ergopti
  - roll
  - alternation
  - home-row
  - same-finger-bigram
related:
  - post:how-ergopti-got-its-name
  - post:how-the-ergopti-layout-was-built
  - post:why-ergopti-puts-e-where-it-is
  - post:ergopti-altgr-symbols-and-direct-numbers
keywords:
  - ergopti history
  - ergopti optimot
  - optim7 layout
  - ergopti vs bepo
  - who made ergopti
pages:
  - ergopti
  - lab-compare
history:
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'Genèse et inspirations'
sources:
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Changelog (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/changelog.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Optimot
    url: https://optimot.fr/
    publisher: Optimot
    accessed: 2026-12-21
  - title: Disposition de clavier bépo
    url: https://bepo.fr/
    publisher: bepo.fr
    accessed: 2026-12-21
  - title: Utilisateur:Adrien Moyaux (Optim7 versions on the BÉPO wiki)
    url: https://bepo.fr/wiki/Utilisateur:Adrien_Moyaux
    publisher: bepo.fr
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

[Ergopti](page:ergopti) did not start as a plan to make a new keyboard
layout. It started as a way to stop learning new ones. This post retells its
origins as the author wrote them on the Ergopti site, in his own first-person
voice.

## A BÉPO user meets Optimot

The story goes back to early 2022, when I discovered the
[Optimot](https://optimot.fr/) layout. By then I had been a
[BÉPO](https://bepo.fr/) user for many years.

Optimot's gains over BÉPO are real. It has far fewer
[same-finger bigrams](term:same-finger-bigram) (SFBs: two keys in a row
typed by the same finger) and places letters better for English. But the
idea of learning Optimot, only to find an even better layout later, did not
appeal to me.

## Building my own instead

I did not want to spend my time learning new layouts, each one better than the
last. The answer was radical: build my own, tuned to my needs.

That takes a lot of time. First you have to understand what makes a good
layout. Then you have to rearrange the keys to make one at least as good as
those already out there, if not better. Finally you have to test it yourself,
because some flaws do not show up in a theoretical
[layout analyser](term:layout-analyser). And to test it, you have to relearn
typing from scratch, every time you try a new layout.

## Optim7, a set of Optimot variants

The first versions of the project were called
[Optim7](https://bepo.fr/wiki/Utilisateur:Adrien_Moyaux). They were direct
offshoots of Optimot. The first goal was to raise the scores on layout
analysers and to fix choices that did not suit me. For example, I wanted the
digits without Shift, which Optimot does not offer: its creator preferred to
put symbols there. How Ergopti later handled digits and symbols is told in
[Symbols on AltGr, digits without Shift](post:ergopti-altgr-symbols-and-direct-numbers).

## Growing apart: rolls first

Ergopti soon moved away from Optimot on several basic points. A key one was my
wish to optimise [rolls](term:roll): two keys of one hand, on different
fingers, pressed in one smooth motion. That meant many trials of letter orders
for the [home row](term:home-row), mostly on the right side, with the
consonants.

One major choice was the order **S N T R** on the right home row, instead of
the **T S R N** of BÉPO and Optimot. NT is the most frequent
consonant–consonant pair, so it makes sense to put it on neighbouring fingers.
On top of that, NTR is typed as a roll too.

The final order of these four letters was designed to get as many consonant
pairs as possible as rolls, for a smooth way of typing. Only ST and TS (as in
"STATS") miss out, because it was impossible to have everything at once.

In short, Ergopti was **designed from the start to maximise rolls without
giving up [hand alternation](term:alternation)**. It has the same hand
alternation as BÉPO or Optimot, and much more frequent rolls for the letters
that do not alternate. The method behind it is in
[How the Ergopti layout was built](post:how-the-ergopti-layout-was-built).

## What changed along the way, and what did not

The layout changed a lot over time. In particular, the key under the left
index changed several times: Q, then P, then W. In the end a special key, ★,
was created there, and É moved to the left ring finger.

Even though making Ergopti took several years, close to 90% of the layout
stayed the same. The changes were mostly moves of a few letters, which meant
short rounds of relearning now and then. Still, most of these changes turned
out not to help. That is why there is no major difference between the first
Optim7 versions and the final Ergopti.

The first version shown to the public was Ergopti 1.1, in October 2024. It
froze the few letters that had kept moving across the 1.0.x test versions.
Later versions are listed in the layout's version history. The Optim7 name
did not last either: [How Ergopti got its name](post:how-ergopti-got-its-name)
tells that part.

## See for yourself

Ergopti, BÉPO and Optimot can be compared side by side on the same text in
[Compare layouts in Ergopti Lab](page:lab-compare). Each layout makes its own
trade-offs; the analyser shows them, it does not pick a winner.
