---
type: term
slug: permissive-hold
locale: en
title: Permissive hold
term: Permissive hold
aliases: [PERMISSIVE_HOLD, balanced flavor, tap-hold-release]
category: input
demo: tap-hold-timeline
summary: Permissive hold is a tap-hold rule that chooses the hold when another key is pressed and released while the tap-hold key is still down. It does so even before the tapping term ends.
description: What permissive hold does, how it differs from hold on other key press, and its names in QMK, ZMK and kanata.
related_terms: [tap-hold, hold-on-other-key-press, tapping-term, home-row-mods, mod-tap]
sources:
  - title: Tap-Hold Configuration Options
    url: https://docs.qmk.fm/tap_hold
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Hold-Tap Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/hold-tap
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: Kanata Configuration Guide
    url: https://jtroo.github.io/config.html
    publisher: kanata
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Permissive hold looks at the order of key releases. It asks one question:
did another key go down and come back up inside the tap-hold key's press?

Take a [layer-tap](term:layer-tap) key that is A when tapped and a layer when
held, and L, which is Right Arrow on that layer. You press A, press L, release
L, then release A, all within the [tapping term](term:tapping-term).

- **Default QMK**: A is a tap, you get "al".
- **Permissive hold**: L was wrapped by A, so A is a hold: you get Right Arrow.

If instead you release A before L (a rolling "a, l"), permissive hold keeps the
tap. That is why it suits fast typing: rolls stay letters, while a deliberate
"hold, press, release" chord becomes a shortcut.

Names in each tool:

| Tool   | Name                      |
| ------ | ------------------------- |
| QMK    | `#define PERMISSIVE_HOLD` |
| ZMK    | `flavor = "balanced"`     |
| kanata | `tap-hold-release`        |

ZMK's documentation says its balanced flavor is similar to QMK's permissive hold. A
quicker cousin is [hold on other key press](term:hold-on-other-key-press), which needs
only a press. On Windows and Linux, Ergoptia uses the same idea for Space, Enter and the
other typing keys it can give a hold: the key struck under them coming up first makes a
hold.

::demo{name="tap-hold-timeline"}
