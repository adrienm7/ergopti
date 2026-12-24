---
type: term
slug: home-row-mods
locale: en
title: Home-row mods
term: Home-row mods
aliases: [HRM, HRMs, home row modifiers]
category: input
demo: home-row-mods-demo
summary: Home-row mods are mod-tap keys on the home row. Each resting key types its letter when tapped and acts as Shift, Ctrl, Alt or the OS key when held.
description: What home-row mods are, why people use them, why they misfire, and the settings QMK and ZMK offer to tame them.
related_terms: [mod-tap, tap-hold, home-row, tapping-term, permissive-hold, modifier-key]
sources:
  - title: Tap-Hold Configuration Options
    url: https://docs.qmk.fm/tap_hold
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Hold-Tap Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/hold-tap
    publisher: ZMK Firmware
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

With home-row mods, your fingers never leave the [home row](term:home-row) to
reach a modifier. On QWERTY, a common order is A, S, D, F as GUI, Alt, Ctrl,
Shift on the left hand, mirrored on J, K, L, ; for the right hand. Hold F and
press the other hand's J to get Shift+J.

The QMK documentation sums up the trade-off well: home-row mods reduce hand
movement and can increase comfort, but because the keys are also used for fast
typing, they are prone to accidental modifiers when you roll keys, and to
accidental letters when you meant a modifier. In its words, "there is no
single perfect configuration for home row mods".

Tools offer several fixes:

- A longer [tapping term](term:tapping-term) for these keys only.
- [Permissive hold](term:permissive-hold) or ZMK's "balanced" flavor.
- **Opposite hands**: QMK's Chordal Hold and ZMK's positional hold-tap
  (`hold-trigger-key-positions`) allow a hold only with a key of the other
  hand.
- **Idle time**: QMK's Flow Tap and ZMK's `require-prior-idle-ms` treat a key
  pressed during fast typing as a tap.

ZMK documents a "timeless" home-row mods setup that combines these, and both
projects say the right values depend on your own typing.

Home-row mods are mostly a firmware feature ([QMK](term:qmk), [ZMK](term:zmk))
or a [kanata](term:kanata) setup. [Ergoptia](page:ergoptia-features) adds them to any keyboard on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}, off until you turn them on.
[Callum mods](term:callum-mods) put the same modifiers on a layer instead, so that no letter ever waits.

::demo{name="home-row-mods-demo"}
