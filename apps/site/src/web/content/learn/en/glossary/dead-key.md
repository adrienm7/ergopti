---
type: term
slug: dead-key
locale: en
title: Dead key
term: Dead key
aliases: [non-spacing key, accent key]
category: input
demo: dead-key-demo
summary: A dead key is a key that types nothing on its own and instead changes the next character you type, usually by adding an accent to it.
description: What a dead key is, how Windows, macOS and Linux handle it, and what happens when the next key cannot take the accent.
related_terms: [compose-key, altgr, shift-level, keyboard-layout, azerty]
sources:
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
  - title: Enter characters with accent marks on Mac
    url: https://support.apple.com/guide/mac-help/enter-characters-with-accent-marks-on-mac-mh27474/mac
    publisher: Apple
    accessed: 2026-12-21
  - title: Compose(5) manual page
    url: https://www.x.org/releases/current/doc/man/man5/Compose.5.xhtml
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: Dead key
    url: https://en.wikipedia.org/wiki/Dead_key
    publisher: Wikipedia
    accessed: 2026-12-21
  - title: French (Legacy, AZERTY) keyboard layout
    url: https://kbdlayout.info/kbdfr
    publisher: kbdlayout.info
    accessed: 2026-12-22
last_reviewed: 2026-12-21
---

A dead key waits. You press it, nothing appears, and the next key you press
comes out changed. On the French [AZERTY](term:azerty) layout, the key right of
P is a circumflex dead key: `^` then `e` gives `ê`.

Microsoft's documentation uses the German circumflex key as its example. If the
next key cannot take the accent, Windows types the accent and then the
letter as two separate characters. A dead key followed by Space usually types
the accent alone.

On a Mac, Apple's ABC layout reaches dead keys with the Option key: Option-N
types a tilde and waits, then `a` gives `ã`. The Keyboard Viewer outlines the
dead keys in orange. On Linux, a dead key sends a keysym such as `dead_grave`,
and the Compose table (the same file the [Compose key](term:compose-key) uses)
lists what each sequence produces.

A layout can put dead keys on any [shift level](term:shift-level), often behind
[AltGr](term:altgr). They save keys: one accent key serves every vowel. The cost
is an extra key press for each accented letter, and a surprise when you meant
the accent itself.

[Dead keys, 1DFH and direct accents](article:dead-keys-1dfh-and-direct-accents) compares
this choice with the others French layouts made.

::demo{name="dead-key-demo"}
