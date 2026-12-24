---
type: term
slug: karabiner-elements
locale: en
title: Karabiner-Elements
term: Karabiner-Elements
aliases: [Karabiner]
category: operating-systems
summary: Karabiner-Elements is a free keyboard customizer for macOS that remaps keys with simple one-to-one rules or with complex rules written in JSON.
description: What Karabiner-Elements does on macOS, the difference between its simple and complex modifications, and related tools.
related_terms: [key-remapping, hammerspoon, kanata, tap-hold, autohotkey]
sources:
  - title: Karabiner-Elements
    url: https://karabiner-elements.pqrs.org/
    publisher: pqrs.org
    accessed: 2026-12-21
  - title: jtroo/kanata
    url: https://github.com/jtroo/kanata
    publisher: GitHub
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Its own site calls it "a powerful and stable keyboard customizer for macOS".
It is free, released into the public domain, and supports both Intel and Apple
silicon Macs.

It has two levels of rules:

- **Simple modifications** change one key into another, for example Caps Lock
  into Escape. You set them in the app's window, without code.
- **Complex modifications** are rules in JSON. They can depend on which keys
  are held, which app is in front, or how long a key is pressed, which allows
  [tap-hold](term:tap-hold) behavior. Many ready-made rules can be imported
  from the internet, such as Vi-style arrow keys.

Karabiner-Elements works on key events, not on characters. To change which
letter a key types, a [.keylayout file](term:keylayout-file) is often the
cleaner tool. To add text features such as [hotstrings](term:hotstring),
people use other programs such as [Hammerspoon](term:hammerspoon).

Other tools rely on part of it: the [kanata](term:kanata) README asks macOS
users to install the Karabiner driver first. Windows users looking for
something similar often use [AutoHotkey](term:autohotkey).

Ergoptia can read a Karabiner-Elements configuration: [How to move key
remaps](article:how-to-import-key-remaps) says what it can reproduce.
