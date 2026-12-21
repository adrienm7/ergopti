---
type: term
slug: tapping-term
locale: en
title: Tapping term
term: Tapping term
aliases: [tapping-term-ms, tap-hold threshold, hold timeout, tap timeout]
category: input
demo: tap-hold-timeline
summary: The tapping term is the time limit, in milliseconds, that separates a tap from a hold on a tap-hold key.
description: What the tapping term is, its usual default, how to tune it, and what goes wrong when it is too short or too long.
related_terms:
  [tap-hold, mod-tap, layer-tap, permissive-hold, hold-on-other-key-press, home-row-mods]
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

Every [tap-hold](term:tap-hold) key needs a deadline. Release the key before
it and you get the tap; keep it down past it and you get the hold. That
deadline is the tapping term.

QMK and ZMK both default to 200 ms (`TAPPING_TERM` in QMK,
`tapping-term-ms` in ZMK). QMK says it can be set per key, and its "dynamic
tapping term" keys let you adjust it live, then copy the value into your
configuration. [Kanata](term:kanata) takes the timeout as a number in each
`tap-hold` action. [Ergoptia](page:ergoptia-features) uses one global delay,
{{data:tap_hold.ergoptia.default_activation_ms}} ms by default, which you can
change globally or per key.

Signs that it is off, from the QMK documentation:

- **Too short**: you trigger the hold by accident when typing.
- **Too long**: you get extra characters when you meant to hold a layer.

On its own, time is a blunt rule. Fast typists press the next key before
releasing the first, so most tools add rules based on other keys, such as
[permissive hold](term:permissive-hold) and
[hold on other key press](term:hold-on-other-key-press), that decide before
the tapping term runs out. [Home-row mods](term:home-row-mods) often need a
longer tapping term than thumb keys.

::demo{name="tap-hold-timeline"}
