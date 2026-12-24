---
type: post
slug: how-the-ergopti-layout-was-built
locale: en
title: How the Ergopti layout was built, in three steps
summary: Ergopti was built in three steps. First the keys were split between the hands, with all vowels on the left, for hand alternation. Then the most used letters went on the home row. Last, letters were swapped to cut same-finger pairs and scissors while keeping as many rolls as possible.
description: The three design steps behind the Ergopti keyboard layout, why its vowels are on the left hand, and what that costs for shortcuts.
related_terms:
  - alternation
  - home-row
  - same-finger-bigram
  - scissor
  - roll
  - bigram
related:
  - post:how-ergopti-began
  - post:why-ergopti-puts-e-where-it-is
  - post:ergopti-known-compromises-in-key-placement
  - article:what-is-keyboard-layout-optimization
keywords:
  - how to design a keyboard layout
  - vowels on the left hand keyboard layout
  - ergopti design
  - hand alternation keyboard layout
pages:
  - ergopti
  - lab-optimise
history:
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'Comment la disposition a été développée'
    removed: true
sources:
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/e258df37b171ae289a60f52f60546f036ebba7be/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Most keyboard layouts that aim at comfort follow a similar recipe. The Ergopti
site describes the one its author used, in three steps. Each step is easy to
state and hard to get right.

## Step 1: split the keys between the two hands

The first step was to share the keys between the left hand and the right hand.
The goal is to get as much [hand alternation](term:alternation) as possible:
the keys most often typed one after the other should be typed by different
hands.

To get there, all the vowels were put on one side of the keyboard. Vowels are
mostly preceded and followed by consonants, so this gives a lot of hand
changes straight away. The idea is far from new: almost every alternative
layout already uses it, such as [Dvorak](term:dvorak), [BÉPO](term:bepo) and
[Optimot](term:optimot).

### Why the vowels are on the left

In Ergopti, the vowels went on the left side. The reason is that most standard
keyboards have fewer keys on that side. The right pinky has three columns of
keys, while the left pinky has only one.

Those extra spots are precious, above all for languages that need more
characters, such as the accented letters of French. Consonants far outnumber
vowels, even counting the French accented vowels. Putting them on the side
with more keys was the logical choice.

### The cost: shortcuts

The only problem with this approach is that useful shortcuts leave the left
hand. They use consonants, like Ctrl + C to copy or Ctrl + V to paste. Ergopti
has an answer so that this is not a problem: it duplicates these shortcuts on
the accented vowels.

## Step 2: put the most used keys closest to the fingers

The second step was to put the most used keys as close as possible to the
fingers. Your fingers are meant to rest on the
[home row](term:home-row), the middle row of letters. So it is natural to put
the most used letters on that row, to cut the moves from finger to key.

Some keys are also easier to reach than others on a standard keyboard, because
fingers have different lengths. For example, the key where AZERTY and QWERTY
have C is easier to reach than the one where they have R: it is easier to move
the left index down than up. So the most used letters went on the home row,
and the others were placed on the other rows by how easy each spot is to
reach.

## Step 3: swap letters to remove awkward pairs

The third step was to move letters to cut
[same-finger bigrams](term:same-finger-bigram) (two keys in a row typed by
the same finger) and [scissors](term:scissor) as much as possible, while
getting as many [rolls](term:roll) as possible. Once again, rolls were the
priority from the very start of the project.

This step was the hardest. Swapping just two keys can turn an excellent layout
into a very average one. You have to keep the most frequent
[bigrams](term:bigram) in mind and make sure that moving a key somewhere else
does not make things worse.

## Where this led

These three steps explain the broad shape of Ergopti. Some of its details,
such as the letter E on the middle finger rather than the index, came out of
the same reasoning: see
[Why Ergopti puts E on the middle finger](post:why-ergopti-puts-e-where-it-is).
Others are compromises the author lists openly, in
[Ergopti's known compromises in key placement](post:ergopti-known-compromises-in-key-placement).

If you want to try this kind of search yourself, with a computer doing the
swapping, [Optimize a layout in Ergopti Lab](page:lab-optimise) searches key
arrangements for a corpus and keeps the one the analyzer scores best.
