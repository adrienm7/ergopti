---
type: article
slug: how-to-move-from-karabiner-elements
locale: en
title: What happens to your Karabiner rules with Ergoptia?
summary: On a Mac, Ergoptia uses Karabiner-Elements for its own tap-holds, so you keep it. Ergoptia reads your rules and lists the ones its settings can reproduce. The others stay in Karabiner-Elements, on keys that Ergoptia does not use.
description: 'Use Ergoptia with Karabiner-Elements: which rules its settings can reproduce, which ones stay in Karabiner, and how to avoid two rules on one key.'
category: input
sources:
  - title: Import remaps from Karabiner-Elements
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/karabiner.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Karabiner-Elements
    url: https://karabiner-elements.pqrs.org/
    publisher: Karabiner-Elements
    accessed: 2026-12-21
  - title: Complex modifications
    url: https://karabiner-elements.pqrs.org/docs/json/complex-modifications-manipulator-definition/
    publisher: Karabiner-Elements
    accessed: 2026-12-21
last_reviewed: 2026-12-24
related_terms:
  - key-remapping
  - tap-hold
  - layer
related:
  - article:how-to-import-key-remaps
  - article:what-are-keyboard-layers
keywords:
  - karabiner alternative
  - karabiner caps lock control escape
  - import karabiner rules
pages:
  - ergoptia-features
---

Karabiner-Elements is the best-known [remapper](term:key-remapping) on Mac. Ergoptia
does not replace it there: it runs its own [tap-holds](term:tap-hold) through it. The
question is who sets which key.

## Which file does Ergoptia read?

Drop `~/.config/karabiner/karabiner.json` on the import window, or a file of rules from
`~/.config/karabiner/assets/complex_modifications`. Ergoptia lists every rule and
changes nothing by itself. The report is described in
[how to import key remaps](article:how-to-import-key-remaps).

## Which rules can Ergoptia reproduce?

- Simple changes, such as Caps Lock that becomes Escape.
- A key that does one thing when held and another when pressed alone, such as Caps Lock
  that is Control when held and Escape alone.

The report covers only the keys Ergoptia sets on every keyboard: Caps Lock, Space, Enter,
the modifiers and a few others. It leaves the letters out, and the Tap-Holds menu has two
places for them. One puts [modifiers on the home row](article:what-are-home-row-mods),
with a rule for each hand. The other changes any key of one keyboard you choose.

## Which rules stay in Karabiner?

- Rules for one application or one keyboard.
- Keys pressed at the same time.
- Shortcuts that need a modifier, shell commands and mouse buttons.

They keep working there. Nothing asks you to give them up.

## How do you avoid two rules on one key?

Set each key in one place. Once a rule is copied into Ergoptia’s settings, remove it
from yours: two layers of rules on the same key get in each other’s way.

## When is it better to write your own rules?

If you change only a few keys, or need rules for one application, Karabiner-Elements
alone does it well and is free. Ergoptia is worth adding for settings made from a menu,
for text expansion, or for the same settings on Windows and Linux
{{data:platforms.ergoptia.linux.badge}}.
