---
type: term
slug: callum-mods
locale: en
title: Callum mods
term: Callum mods
aliases: [Callum-style mods, one-shot modifiers on a layer, layer mods]
category: input
summary: Callum mods are one-shot modifiers placed on the home row of a layer. You hold the layer key, tap Ctrl or Shift, let go, then press the key to modify.
description: What Callum mods are, how they differ from home-row mods, why they need no timing, and what they cost compared with a mod-tap.
related_terms: [home-row-mods, one-shot-key, layer, navigation-layer, mod-tap, tapping-term]
related: [article:what-are-home-row-mods, article:what-are-keyboard-layers]
sources:
  - title: A keymap for 34 keys with 4 layers and no mod-tap (users/callum)
    url: https://github.com/callum-oakley/qmk_firmware/tree/master/users/callum
    publisher: Callum Oakley
    accessed: 2026-12-24
  - title: One Shot Keys
    url: https://docs.qmk.fm/one_shot_keys
    publisher: QMK Firmware
    accessed: 2026-12-24
last_reviewed: 2026-12-24
---

The name comes from Callum Oakley, who published a keymap for a 34-key keyboard with
no room for separate Ctrl and Shift keys. [Home-row mods](term:home-row-mods) are the
usual answer there. Oakley reports making too many
mistakes with them, and chose something else.

The letters stay plain letters. The modifiers live on a [layer](term:layer), on the
same resting keys, and they are [one-shot](term:one-shot-key): each one waits for the
next key. To type Ctrl+T, you hold the layer key, tap Ctrl, release both, then
tap T. Several modifiers can be queued before the last key.

What you gain is certainty. A home-row mod has to guess between a letter and a
modifier, so it depends on a [tapping term](term:tapping-term). Here nothing is
ambiguous, and Oakley's version has no timers at all. You can go as fast as you
like, and your letters are never late.

What you pay is one more key per shortcut: the layer key comes first. It feels long at
the beginning, and those places on the layer cannot hold anything else.

Neither is better for everyone. Fast typists who fight misfires tend to like Callum
mods; people who hold a modifier for several shortcuts in a row may prefer home-row
mods.
