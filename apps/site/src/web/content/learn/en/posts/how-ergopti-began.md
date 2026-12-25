---
type: post
slug: how-ergopti-began
locale: en
title: How Ergopti began, and how it got its name
summary: Ergopti started in early 2022, when its author chose to build a layout of his own instead of learning one more. First a set of Optimot variants called Optim7, it grew apart to get more rolls. After a time as HyperTexte, too common a word to find, it took its name from ergonomics and optimization.
description: The origins of the Ergopti keyboard layout, in its author's words, from BÉPO and Optimot to Optim7, then HyperTexte, and what the name Ergopti means.
related_terms:
  - bepo
  - optimot
  - ergopti
  - roll
  - alternation
  - home-row
  - same-finger-bigram
related:
  - post:how-the-ergopti-layout-was-built
  - post:why-ergopti-puts-e-where-it-is
  - post:ergopti-altgr-symbols-and-direct-numbers
keywords:
  - ergopti history
  - ergopti optimot
  - optim7 layout
  - ergopti name meaning
  - hypertexte keyboard layout
  - ergopti vs bepo
  - who made ergopti
pages:
  - ergopti
  - lab-compare
history:
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'Genèse et inspirations'
    removed: true
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'HyperTexte'
    removed: true
sources:
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Changelog (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/changelog.svelte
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
[layout analyzer](term:layout-analyzer). And to test it, you have to relearn
typing from scratch, every time you try a new layout.

## Optim7, a set of Optimot variants

The first versions of the project were called
[Optim7](https://bepo.fr/wiki/Utilisateur:Adrien_Moyaux). They were direct
offshoots of Optimot. The first goal was to raise the scores on layout
analyzers and to fix choices that did not suit me. For example, I wanted the
digits without Shift, which Optimot does not offer: its creator preferred to
put symbols there. How Ergopti later handled digits and symbols is told in
[Symbols on AltGr, digits without Shift](post:ergopti-altgr-symbols-and-direct-numbers).

## Growing apart: rolls first

Ergopti soon moved away from Optimot on several basic points. A key one was my
wish to optimize [rolls](term:roll): two keys of one hand, on different
fingers, pressed in one smooth motion. That meant many trials of letter orders
for the [home row](term:home-row), mostly on the right side, with the
consonants.

One major choice was the order **S N T R** on the right home row, instead of
the **T S R N** of BÉPO and Optimot. NT is the most frequent
consonant–consonant pair, so it makes sense to put it on neighboring fingers.
On top of that, NTR is typed as a roll too.

The final order of these four letters was designed to get as many consonant
pairs as possible as rolls, for a smooth way of typing. Only ST and TS (as in
"STATS") miss out, because it was impossible to have everything at once.

In short, Ergopti was **designed from the start to maximize rolls without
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
Later versions are listed in the layout's version history.

## Two names before Ergopti

The Optim7 name did not last. At some point it became clear that the layout
was no longer a simple variant of Optimot, and it needed a name of its own.

A user called **Zigmund** on Discord spent a long time with me
looking for a name as well found as Optimot's. Thanks to his suggestion,
**HyperTexte** was chosen first.

It later proved a poor choice, because the word was already used on many
websites. That is no surprise, given how often French pages mention a "lien
hypertexte" (a hyperlink). Finding the layout, for example through a search
engine, became hard. The presentation site did not even show up on the first
page of results.

About a month after the layout's public release (version 1.1, in October 2024,
according to the version history), HyperTexte was renamed **Ergopti**, its
final name.

The name reflects both the ergonomics and the optimization of the layout, with
the letter O joining the two: ergo[nomie] and opti[misation] in French, the
same roots as "ergonomics" and "optimization" in English. It is also
short, at an ideal length of 7 letters, and rare online. Once the new name was
found, the domain [ergopti.fr](https://ergopti.fr) was registered at the same
time.

## See for yourself

Ergopti, BÉPO and Optimot can be compared side by side on the same text in
[Compare layouts in Ergopti Lab](page:lab-compare). Each layout makes its own
trade-offs; the analyzer shows them, it does not pick a winner.
