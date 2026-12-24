---
type: term
slug: base-layer
locale: en
title: Base layer
term: Base layer
aliases: [default layer, layer 0, main layer]
category: input
demo: layer-switcher
summary: The base layer is the layer a keyboard uses when no other layer is active, usually the one that types the letters of your layout.
description: What the base layer is, why most of your typing happens there, and how firmware lets you change it.
related_terms: [layer, keyboard-layout, navigation-layer, symbol-layer, shift-level]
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

The base layer is where you start and where you come back. Every other
[layer](term:layer) sits on top of it. When you release a layer key, the
keyboard falls back to the base layer.

In QMK it is called the "default layer": the documentation describes it as the
always-active base layer that other layers stack on top of. `DF(layer)`
changes it until the keyboard loses power, and `PDF(layer)` changes it
permanently, for example to switch between [QWERTY](term:qwerty) and
[Dvorak](term:dvorak). In ZMK, layers are numbered from 0 in the order the
keymap defines them, and `&to` turns on one layer and turns off all the others
except the default one.

Most of your typing happens on the base layer, so it holds the letters and the
most common punctuation of your [keyboard layout](term:keyboard-layout). Layout
analyzers mostly score what happens there, with Shift and other levels counted
as extra presses.

Without custom firmware, the base layer is simply level 1 of your layout: the
characters you get with no [modifier key](term:modifier-key) held.

::demo{name="layer-switcher"}
