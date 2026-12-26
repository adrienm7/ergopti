---
type: term
slug: layer
locale: en
title: Layer
term: Layer
aliases: [keyboard layer, keymap layer]
category: input
demo: layer-switcher
summary: A layer is a complete set of key meanings that can be switched on over the normal keys. While it is active, the same physical keys type other characters or commands.
description: What a keyboard layer is, how layers stack and switch in QMK, ZMK and kanata, and how Ergoptia adds one in software.
related_terms: [base-layer, navigation-layer, symbol-layer, number-layer, layer-tap, shift-level]
sources:
  - title: Layers
    url: https://docs.qmk.fm/feature_layers
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Layer Behaviors
    url: https://zmk.dev/docs/keymaps/behaviors/layers
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A layer lets a few keys do many jobs. Think of a laptop's Fn key: while you
hold it, the top row controls volume and brightness instead of typing F1 to
F12. Compact and [split keyboards](term:split-keyboard) rely on layers because
they have too few keys for everything.

There are several ways to reach a layer:

- **Momentary**: active only while a key is held (QMK `MO`, ZMK `&mo`).
- **Toggle**: one press turns it on, the next turns it off (`TG`, `&tog`).
- **Tap-hold**: a [layer-tap](term:layer-tap) key types a letter when tapped
  and holds the layer when held.
- **One-shot**: active for the next key only (see
  [one-shot key](term:one-shot-key)).

Layers stack. QMK and ZMK both allow several at once, on top of the
[base layer](term:base-layer). A key left "transparent" on an upper layer falls
through to the layer below it.

A [shift level](term:shift-level) is a layer the operating system manages itself: Shift
and AltGr switch levels without any extra software. Other layers need firmware
([QMK](term:qmk), [ZMK](term:zmk)) or a remapping program such as [kanata](term:kanata).
[Ergoptia](page:ergoptia) adds a [navigation layer](term:navigation-layer) in software
on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}, held by default
with the left Alt key (the left Command key on a Mac).

::demo{name="layer-switcher"}
