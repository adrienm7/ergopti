---
type: term
slug: navigation-layer
locale: en
title: Navigation layer
term: Navigation layer
aliases: [nav layer, arrow layer, extend layer]
category: input
demo: layer-switcher
summary: A navigation layer is a layer that turns keys under your fingers into arrows, Home, End, Page Up, Page Down and editing commands while it is held.
description: What a navigation layer is, why it saves reaching for the arrow keys, and how firmware and Ergoptia provide one.
related_terms: [layer, base-layer, layer-tap, symbol-layer, home-row]
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Layer Behaviors
    url: https://zmk.dev/docs/keymaps/behaviors/layers
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: 'Ergonomic Keyboard Mods: Extend Layer'
    url: https://colemakmods.github.io/ergonomic-mods/extend.html
    publisher: ColemakMods
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

On a standard keyboard the arrows, Home and End are far from the
[home row](term:home-row), so editing text means moving your hand away and
back. A navigation layer brings them under your fingers. You hold a key, and
for example I, J, K and L (on QWERTY) become Up, Left, Down and Right. Other
keys can become Home, End, Page Up, Page Down, Backspace, Delete, or shortcuts
such as "word left".

Because you usually hold a [modifier key](term:modifier-key) such as Shift or
Ctrl together with an arrow, many navigation layers keep modifiers on the
other hand, so Shift plus an arrow still selects text.

Firmware such as [QMK](term:qmk) and [ZMK](term:zmk) builds it as an ordinary
[layer](term:layer), often on a [layer-tap](term:layer-tap) thumb key. In the
Colemak community, it is commonly known as the "Extend" layer.

[Ergoptia](page:ergoptia-features) adds one in software on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}. By default on Windows and Linux, holding the
left Alt key turns the letter keys into navigation actions (arrows, word and line moves,
window management, volume), and tapping it types Backspace. The keys of the layer are
data you can change, not fixed code.

::demo{name="layer-switcher"}
