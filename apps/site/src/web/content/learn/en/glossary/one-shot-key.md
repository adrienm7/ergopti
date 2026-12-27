---
type: term
slug: one-shot-key
locale: en
title: One-shot key
term: One-shot key
aliases: [sticky key, one-shot modifier, OSM, OSL, sticky shift, latched modifier]
category: input
demo: one-shot-demo
summary: A one-shot key is a modifier or layer key that you tap once and that then applies to the next key only, so you never have to hold it.
description: What one-shot (sticky) keys are, how QMK, ZMK and Ergoptia implement them, and how they differ from the accessibility Sticky Keys.
related_terms: [modifier-key, layer, caps-word, tap-hold, mod-tap]
sources:
  - title: One Shot Keys
    url: https://docs.qmk.fm/one_shot_keys
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Sticky Key Behavior
    url: https://zmk.dev/docs/keymaps/behaviors/sticky-key
    publisher: ZMK Firmware
    accessed: 2026-12-21
  - title: The XKB keymap text format, V1 and V2
    url: https://xkbcommon.org/doc/current/keymap-text-format-v1-v2.html
    publisher: libxkbcommon
    accessed: 2026-12-21
  - title: Change Keyboard settings for accessibility on Mac
    url: https://support.apple.com/guide/mac-help/change-keyboard-settings-for-accessibility-mchlae61a6de/mac
    publisher: Apple
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

Holding Shift while you press a letter is a small stretch, repeated thousands
of times a day. A one-shot Shift removes the hold: tap Shift, release it, then
tap `a`, and you get `A`. The next key after that is lowercase again.

QMK's one-shot modifiers (`OSM(MOD_LSFT)`) and one-shot layers (`OSL(layer)`)
stay active until the next key is pressed. Held down, they work like normal
modifiers. Tapping one five times in a row locks it, and a timeout can release
it. ZMK calls the same idea a sticky key (`&sk LSHIFT`); by default it waits
one second for the next key, set by `release-after-ms`. On Linux, XKB calls
this state "latched": active from one press until the next non-modifier key.

Operating systems have a related accessibility setting, called Sticky Keys on a
Mac. It lets you press the keys of a shortcut one at a time instead of holding
them together.

[Ergoptia](page:ergoptia-features) has a one-shot Shift on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}. By default on Windows and Linux it is the tap
of the right Ctrl key. It capitalizes the next character, gives a few special results
for some punctuation (a one-shot Shift then a comma types " ;"), and cancels itself
after a short delay if no key follows. See also [Caps Word](term:caps-word) for whole
words.

::demo{name="one-shot-demo"}
