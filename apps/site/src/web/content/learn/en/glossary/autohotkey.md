---
type: term
slug: autohotkey
locale: en
title: AutoHotkey
term: AutoHotkey
aliases: [AHK, AutoHotkey v2]
category: operating-systems
summary: AutoHotkey is a free, open-source scripting language for Windows that can remap keys, create keyboard shortcuts and expand hotstrings.
description: What AutoHotkey is, how it remaps keys and defines hotstrings, and how the Ergoptia app uses it on Windows.
related_terms: [hotstring, key-remapping, scancode, virtual-key-code, hammerspoon, kanata]
sources:
  - title: AutoHotkey
    url: https://www.autohotkey.com/
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Remapping Keys (Keyboard, Mouse and Controller)
    url: https://www.autohotkey.com/docs/v2/misc/Remap.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: List of Keys (Keyboard, Mouse and Controller)
    url: https://www.autohotkey.com/docs/v2/KeyList.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

An AutoHotkey script is a text file that runs in the background. Three of its
features matter most for typing:

- **Remapping.** The line `a::b` makes the A key send B. The documentation
  notes that this is "generally not as pure and effective" as remapping in the
  Windows registry, but the registry method needs a reboot for each change.
- **Hotkeys.** A key or combination can run any code, which allows
  [layers](term:layer) and [tap-hold](term:tap-hold) keys written in the
  script.
- **[Hotstrings](term:hotstring).** A typed abbreviation is replaced by a
  longer text.

Keys can be named by their label, by their
[virtual-key code](term:virtual-key-code) (`VKnn`) or by their
[scancode](term:scancode) (`SCnnn`). The scancode form keeps working whatever
[keyboard layout](term:keyboard-layout) is active; the built-in Key History
window shows the code of any key.

The Ergoptia app's Windows driver is written in AutoHotkey v2. It provides the app's
hotstrings, tap-hold keys and layers on Windows. On macOS,
[Hammerspoon](term:hammerspoon) runs the hotstrings, and a Karabiner runtime shipped
with the app runs the tap-holds and layers. On Linux, an evdev daemon does it all. See
[Ergoptia features](page:ergoptia-features). Other Windows options include
[kanata](term:kanata).
