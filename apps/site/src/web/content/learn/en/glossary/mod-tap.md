---
type: term
slug: mod-tap
locale: en
title: Mod-tap
term: Mod-tap
aliases: [MT, modifier-tap]
category: input
demo: tap-hold-timeline
summary: A mod-tap key is a tap-hold key that types a normal key when tapped. When held, it acts as a modifier such as Shift, Ctrl, Alt or the OS key.
description: What a mod-tap key is, how QMK, ZMK and kanata write it, and where people put mod-taps.
related_terms: [tap-hold, layer-tap, home-row-mods, modifier-key, tapping-term]
sources:
  - title: Mod-Tap
    url: https://docs.qmk.fm/mod_tap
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

A mod-tap is the most common kind of [tap-hold](term:tap-hold) key. Its hold
side is a [modifier key](term:modifier-key). The QMK documentation's own
example: a key that sends Escape when tapped and works as Ctrl or Shift when
held.

How the main tools write it:

| Tool   | Syntax                      | Meaning                    |
| ------ | --------------------------- | -------------------------- |
| QMK    | `MT(MOD_LCTL, KC_ESC)`      | Ctrl when held, Escape tap |
| QMK    | `LSFT_T(KC_A)`              | Shift when held, A tap     |
| ZMK    | `&mt LEFT_SHIFT A`          | Shift when held, A tap     |
| kanata | `(tap-hold 200 200 a lsft)` | Shift when held, A tap     |

Modifiers can be combined: QMK's `MT(MOD_LCTL | MOD_LSFT, KC_ESC)` holds Ctrl
and Shift together.

ZMK's built-in mod-tap uses the "hold-preferred" flavor by default: pressing
another key while it is down makes it a hold. QMK by default waits for the
[tapping term](term:tapping-term), with options such as
[permissive hold](term:permissive-hold) to decide sooner.

People put mod-taps on keys that are rarely held for typing: Caps Lock, Escape,
Space, Enter, or the thumb keys. Putting them on letters gives
[home-row mods](term:home-row-mods), which need more tuning because letters are
pressed in fast rolls. [Ergoptia](page:ergoptia-features) makes mod-taps on
modifier and edge keys in software, such as Caps Lock that holds Ctrl.

::demo{name="tap-hold-timeline"}
