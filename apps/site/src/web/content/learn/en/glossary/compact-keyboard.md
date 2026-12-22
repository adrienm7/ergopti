---
type: term
slug: compact-keyboard
locale: en
title: Compact keyboard
term: Compact keyboard
aliases: [small keyboard, tenkeyless, TKL, reduced keyboard]
category: hardware
summary: A compact keyboard has fewer keys than a full-size board, dropping parts such as the number pad or the function row and reaching the missing keys through layers or other shortcuts.
description: What a compact keyboard is, from tenkeyless boards to very small ergonomic ones, and how layers make up for the missing keys.
related_terms:
  [layer, thumb-cluster, split-keyboard, ortholinear-keyboard, navigation-layer, number-layer]
sources:
  - title: Computer keyboard
    url: https://en.wikipedia.org/wiki/Computer_keyboard
    publisher: Wikipedia
    accessed: 2026-12-22
  - title: 'The Voyager: A powerful, low-profile, split ergonomic keyboard'
    url: https://www.zsa.io/voyager
    publisher: ZSA Technology Labs
    accessed: 2026-12-22
  - title: Glossary of QMK Terms
    url: https://docs.qmk.fm/reference_glossary
    publisher: QMK Firmware
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

A full-size US board typically has 104 keys, and 105 is the norm in much of
the rest of the world. Smaller boards remove whole groups of keys:

- a **tenkeyless** (TKL) board drops the number pad;
- **laptop** keyboards usually have a reduced set of keys and fewer duplicates;
- small **ergonomic** boards go much further. ZSA's Voyager, for example, has
  52 keys and says this "minimizes reach".

The missing keys do not disappear; they move to [layers](term:layer). As QMK
puts it, a layer lets "a key serve multiple purposes". Holding a thumb key can
turn the letter keys into a [number layer](term:number-layer) or a
[navigation layer](term:navigation-layer) with arrows. The upside is that
fingers rarely leave the [home row](term:home-row). The cost is a learning
curve, and some shortcuts need a little more thought.

Smaller is not automatically better: check where the layers put the keys you
use most, and which keys, such as those of a [thumb cluster](term:thumb-cluster),
switch layers. On an ordinary laptop keyboard, an app such as
[Ergoptia](page:ergoptia) can add layers and [tap-hold](term:tap-hold) keys
in software instead.
