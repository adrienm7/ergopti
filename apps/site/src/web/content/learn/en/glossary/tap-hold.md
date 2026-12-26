---
type: term
slug: tap-hold
locale: en
title: Tap-hold
term: Tap-hold
aliases: [dual-role key, dual-function key, hold-tap]
category: input
demo: tap-hold-timeline
summary: A tap-hold key is a key that does one thing when you tap it quickly and something else, often a modifier or a layer, when you hold it down.
description: What a tap-hold key is, how a keyboard decides between tap and hold, and how QMK, ZMK, kanata and Ergoptia implement it.
related_terms:
  [mod-tap, layer-tap, tapping-term, permissive-hold, hold-on-other-key-press, home-row-mods]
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

A tap-hold key gives one key two jobs. Caps Lock, for example, can type Enter
when tapped and act as Ctrl when held. The keys you already rest on start
doing more, so your hands move less.

The hard part is the decision. When you press the key, the keyboard cannot yet
know which one you mean. It waits for one of these signals:

- **Time**: released before the [tapping term](term:tapping-term) means tap;
  still down after it means hold.
- **Other keys**: another key pressed, or pressed and released, while the
  tap-hold key is down. Rules such as
  [permissive hold](term:permissive-hold) and
  [hold on other key press](term:hold-on-other-key-press) use this to decide
  sooner.

QMK calls these "dual-role keys" and offers [mod-tap](term:mod-tap) and
[layer-tap](term:layer-tap). ZMK names the behavior "hold-tap" and lets you pick
a "flavor" for the decision. [Kanata](term:kanata) does the same in software
with `tap-hold`, `tap-hold-press` and `tap-hold-release`.

[Ergoptia](page:ergoptia-features) does it in software too: AutoHotkey on Windows, its
own evdev engine on Linux, and a background Karabiner runtime it ships on macOS. By
default on Windows and Linux, Caps Lock types Enter when tapped and holds Ctrl, and the
left Alt types Backspace and holds the [navigation layer](term:navigation-layer). It
offers tap-holds on modifier and edge keys (Caps Lock, Shift, Ctrl, Alt, Space, Enter,
Backspace…). On letters, it offers [home-row mods](term:home-row-mods), off until you
turn them on.

::demo{name="tap-hold-timeline"}
