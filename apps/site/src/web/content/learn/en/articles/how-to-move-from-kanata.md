---
type: article
slug: how-to-move-from-kanata
locale: en
title: Should you move from Kanata to Ergoptia?
summary: Often not. Kanata changes any key and allows as many layers as you want. Ergoptia sets the keys around the letters, puts modifiers on the home row and has one navigation layer. It suits people who use Kanata for Caps Lock, Space, the thumbs or the home row.
description: 'Kanata or Ergoptia: what Ergoptia can take over from a .kbd file, what it cannot, and who should keep Kanata.'
category: input
sources:
  - title: Import remaps from Kanata
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/kanata.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Kanata
    url: https://github.com/jtroo/kanata
    publisher: jtroo
    accessed: 2026-12-21
  - title: Kanata configuration guide
    url: https://github.com/jtroo/kanata/blob/main/docs/config.adoc
    publisher: jtroo
    accessed: 2026-12-21
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - home-row-mods
  - layer
related:
  - article:how-to-import-key-remaps
  - article:what-are-home-row-mods
  - article:what-are-keyboard-layers
keywords:
  - kanata alternative
  - kanata without configuration file
  - import kanata kbd
pages:
  - ergoptia-features
---

Kanata and Ergoptia both change what a key does, on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}. They do not go equally far, so read what is lost
before you move.

## Which part of a file can Ergoptia take over?

Drop your `.kbd` file on the import window. Ergoptia reads its first layer and gives
the settings to copy for:

- [tap-holds](term:tap-hold) on the keys it knows, such as Caps Lock, Space, Enter and
  the modifiers;
- a key that holds one or several modifiers, or the navigation layer;
- simple changes, such as Caps Lock that becomes Escape.

Nothing is changed for you. The report is described in
[how to import key remaps](article:how-to-import-key-remaps).

[Modifiers on the letters](article:what-are-home-row-mods) are not in the report. They
have a window of their own, in the Tap-Holds menu, and stay off until you turn them on.
There you choose the order, try it, and set which hand types each key.

## What would you lose?

- Times of its own for each letter. In Ergoptia, the letters of the home row share the
  same ones.
- Letters that do anything else. On every keyboard at once, a letter can only hold a
  modifier. On macOS and Linux, any key of one chosen keyboard can change.
- [Layers](article:what-are-keyboard-layers) other than navigation.
- Macros, and keys pressed together to do something else.

## Who should keep Kanata?

Anyone whose hands rely on one of these. For modifiers on the letters alone, both do the
main thing. By default, a held letter is a modifier only for the keys of the other hand.

## Who would gain from Ergoptia?

People who use Kanata for a few thumb keys or for the home row, and would rather set them
from a menu than in a file. They also get text expansion and corrections in the same app.

## Can both run together?

We have not tested it. Two programs that read the same keys can get in each other’s way.
If you try, turn off the tap-holds of Ergoptia and keep its
[hotstrings](term:hotstring).
