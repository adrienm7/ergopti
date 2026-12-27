---
type: term
slug: hold-on-other-key-press
locale: en
title: Hold on other key press
term: Hold on other key press
aliases: [HOLD_ON_OTHER_KEY_PRESS, hold-preferred flavor, tap-hold-press]
category: input
demo: tap-hold-timeline
summary: Hold on other key press is a tap-hold rule that chooses the hold as soon as any other key is pressed while the tap-hold key is down.
description: What hold on other key press does, where it works well, why it misfires in fast typing, and its names in QMK, ZMK and kanata.
related_terms: [tap-hold, permissive-hold, tapping-term, mod-tap, home-row-mods]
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

This rule decides early. The moment another key goes down while the
[tap-hold](term:tap-hold) key is held, it becomes a hold, without waiting for
the [tapping term](term:tapping-term) or for any release.

The QMK documentation's example: press a layer-tap A, press L, release A, then
release L, all quickly. By default A is a tap. With
[permissive hold](term:permissive-hold) A is still a tap, because L was not
released inside A's press. With hold on other key press, A is a hold.

| Tool   | Name                              |
| ------ | --------------------------------- |
| QMK    | `#define HOLD_ON_OTHER_KEY_PRESS` |
| ZMK    | `flavor = "hold-preferred"`       |
| kanata | `tap-hold-press`                  |

ZMK uses hold-preferred by default for its mod-tap and says it "may work well
for a ctrl/escape key" but might not suit
[home-row mods](term:home-row-mods). The reason: when you type fast you often
press the next letter before releasing the previous one, and this rule turns
that overlap into a modifier.

It suits keys you rarely roll over, such as Caps Lock as Ctrl or Escape. On a key such
as Caps Lock, Ergoptia takes a modifier hold at key-down, so a shortcut works at once,
and gives the tap only when the key comes up alone within its threshold.

::demo{name="tap-hold-timeline"}
