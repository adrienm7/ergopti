---
type: term
slug: number-layer
locale: en
title: Number layer
term: Number layer
aliases: [num layer, numpad layer, numbers layer]
category: input
demo: layer-switcher
summary: A number layer is a layer that turns a group of keys, often under one hand, into the digits 0 to 9 laid out like a numeric keypad.
description: What a number layer is, why compact keyboards use one, and the trade-off with a number row.
related_terms: [layer, symbol-layer, base-layer, compact-keyboard, layer-tap]
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Layer Behaviors
    url: https://zmk.dev/docs/keymaps/behaviors/layers
    publisher: ZMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Many [compact keyboards](term:compact-keyboard) have no number row. They put
the digits on a [layer](term:layer) instead. For example, a layer can copy a
numeric keypad onto the right hand: 7 8 9 on the top row, 4 5 6 on the
[home row](term:home-row) and 1 2 3 below, with 0 on a thumb. Another can
keep the digits in a single row, in the order of a number row.

The layer is usually reached with a held thumb key, such as a
[layer-tap](term:layer-tap), or toggled on for long runs of numbers such as a
spreadsheet. In [QMK](term:qmk) that is `MO` or `LT` for a held layer and `TG`
for a toggle; [ZMK](term:zmk) has `&mo`, `&lt` and `&tog`.

The trade-off: digits move closer to the home row, but every number now costs
a held key, and you lose the habit of a fixed number row. Layouts such as
French [AZERTY](term:azerty) need Shift for digits, which is a reason some
alternative layouts give direct access to them instead.

::demo{name="layer-switcher"}
