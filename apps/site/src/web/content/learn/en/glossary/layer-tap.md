---
type: term
slug: layer-tap
locale: en
title: Layer-tap
term: Layer-tap
aliases: [LT, layer tap key]
category: input
demo: layer-switcher
summary: A layer-tap key is a tap-hold key that types a normal key when tapped and turns on a layer for as long as it is held.
description: What a layer-tap key is, how QMK, ZMK and Ergoptia use it, and why it suits thumb keys.
related_terms: [tap-hold, mod-tap, layer, navigation-layer, tapping-term]
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Hold-Tap Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/hold-tap
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Layer Behaviors
    url: https://zmk.dev/docs/keymaps/behaviors/layers
    publisher: ZMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A layer-tap works like a [mod-tap](term:mod-tap), but its hold side is a
[layer](term:layer) instead of a modifier. Tap it and you get its key; hold it
and the other keys change meaning until you let go.

In QMK it is `LT(layer, kc)`: "momentarily activates layer when held, and sends
kc when tapped". `LT(1, KC_SPC)` is Space on a tap and layer 1 on a hold. In ZMK
it is `&lt 1 SPACE`, and its default flavor is "tap-preferred": only the
[tapping term](term:tapping-term) decides, so another key pressed quickly does
not turn on the layer by accident.

Thumb keys are the usual home for layer-taps. Space, Enter or Backspace stay
where they are, and the same thumb opens a
[navigation layer](term:navigation-layer), a [number layer](term:number-layer)
or a [symbol layer](term:symbol-layer). The catch: a layer-tap on Space can
eat a space when you type fast, which is why tools add rules for keys struck in
the flow of text.

[Ergoptia](page:ergoptia-features) offers the same idea in software: by default on
Windows and Linux the left Alt types Backspace when tapped and holds the navigation
layer. For Space, Enter, Tab, Backspace, Delete and Escape with a hold, it waits for the
next keys on Windows and Linux: if two more keys are struck before any key comes up, you
are typing, so it is a tap.

::demo{name="layer-switcher"}
