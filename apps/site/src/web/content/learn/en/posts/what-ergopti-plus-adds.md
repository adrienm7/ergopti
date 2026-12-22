---
type: post
slug: what-ergopti-plus-adds
locale: en
title: What Ergopti+ adds, and where its ideas come from
summary: Ergopti+ extends the Ergopti layout. Its ★ key repeats the previous key and a comma key cuts same-finger pairs, so that once mastered almost no same-finger bigrams remain. The repeat key comes from English layouts, and changing key combinations with AutoHotkey from the Boo layout.
description: How Ergopti+ removes nearly all same-finger bigrams with a repeat key, and the layouts it borrowed its ideas from, such as Boo.
related_terms:
  - repeat-key
  - magic-key
  - same-finger-bigram
  - same-key-repeat
  - roll
  - autohotkey
related:
  - post:ergopti-remaining-same-finger-bigrams
  - post:ergopti-known-compromises-in-key-placement
  - post:how-ergopti-began
  - post:how-we-measure-sfb
keywords:
  - ergopti plus
  - keyboard repeat key
  - magic key keyboard layout
  - boo layout autohotkey
pages:
  - ergoptia
  - ergoptia-features
history:
  - path: apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    text: 'Atouts d'
sources:
  - title: Genèse et inspirations (Ergopti information page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergopti/informations/genese_sources.svelte
    publisher: Ergopti repository
    accessed: 2026-12-21
  - title: Boo layout
    url: https://ballerboo.github.io/boolayout/
    publisher: ballerboo
    accessed: 2026-12-21
  - title: Exclusive Ergopti+ features (Ergoptia page source)
    url: https://github.com/adrienm7/ergopti/blob/dev/apps/site/src/web/routes/ergoptia/ErgoptiExclusives.svelte
    publisher: Ergopti repository
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Ergopti is a keyboard layout. **Ergopti+** is its extended version, designed
from the start as an add-on to the layout. Its extras run in the
[Ergoptia](page:ergoptia) app. This post sums up what the Ergopti site says it
brings, and where the ideas came from.

## A layout that already scores well, pushed further

According to its author, Ergopti stands out first through its scores in
French, English and programming, where it competes with the best current
layouts. Ergopti+ pushes that efficiency further still. The author calls the
result exceptional, and says the word is not too strong.

Once mastered, Ergopti+ removes
[same-finger bigrams](term:same-finger-bigram) (SFBs: two keys in a row
typed by the same finger) almost entirely. That includes the ones caused by
pressing the same key twice, a [same-key repeat](term:same-key-repeat).

## The ★ key and the comma key

Two keys make this possible:

- The special **★** key repeats the previous key, so a double letter no longer
  needs the same finger twice. This kind of key is called a
  [repeat key](term:repeat-key), and the site says it works with a fluency not
  seen before.
- The **comma** key also helps reduce SFBs.

The ★ key sits under the left index, in a spot chosen with Ergopti+ in mind;
[Ergopti's known compromises in key placement](post:ergopti-known-compromises-in-key-placement)
explains why. The SFBs that Ergopti+ removes are listed in
[The same-finger bigrams Ergopti still has](post:ergopti-remaining-same-finger-bigrams).

## Ideas borrowed from other layouts

The author is clear that the repeat key is not an Ergopti idea. It comes from
one, or even several, English-language layouts.

Other ideas were borrowed too. One is the use of
[AutoHotkey](term:autohotkey) (AHK) in the
[Boo layout](https://ballerboo.github.io/boolayout/) to change what key
combinations do. This lets you get even more [rolls](term:roll) on
neighbouring keys whose pairs do not form usual bigrams.

## CH, WH and OW as rolls

This is how Ergopti+ can have the rolls CH, WH and OW/WO at the same time: the
mechanism is applied to the letter W. Having CH and WH as rolls was a goal
from the very start, because both pairs are very common. The author describes
typing them as rolls as exceptionally comfortable.
