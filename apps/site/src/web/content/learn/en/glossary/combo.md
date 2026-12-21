---
type: term
slug: combo
locale: en
title: Combo
term: Combo
aliases: [chord, key combo, chorded key]
category: input
summary: A combo is a group of keys pressed at the same moment that the keyboard treats as one new key, such as J and K together sending Escape.
description: What a keyboard combo is, how QMK, ZMK and kanata define one, and how it differs from a shortcut.
related_terms: [tap-hold, layer, one-shot-key, modifier-key, keyboard-firmware]
sources:
  - title: Combos
    url: https://docs.qmk.fm/features/combo
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Combos
    url: https://zmk.dev/docs/keymaps/combos
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A shortcut such as Ctrl+C holds one key and then presses another. A combo is
different: you press two or more keys together, within a few milliseconds, and
the keyboard replaces them with something else. ZMK's documentation gives the
example of Q and W together typing Escape. If you press the same keys one after
the other, slower than the combo's time window, you get the two letters as
usual.

Combos add keys without adding hardware. That is why they are popular on small
[split keyboards](term:split-keyboard) with few keys. Common uses: Escape,
Tab, Enter, brackets, or switching a [layer](term:layer).

How the tools set them up:

- **QMK** lists the keys and the result (`COMBO_ENABLE`), with a "combo term"
  as the window; the combo can send any keycode, even a [mod-tap](term:mod-tap).
- **ZMK** lists key positions and a `timeout-ms`, and runs combos before the
  rest of the keymap.
- **[Kanata](term:kanata)** calls them chords.

The cost is accidental triggers: two neighbouring letters struck together in
fast typing can fire a combo. Picking keys that rarely appear side by side in
your language helps. [Ergoptia](page:ergoptia-features) has key combinations
of two modifier or edge keys (such as Escape then Tab) pressed within a short
delay, which it can bind to an action.
