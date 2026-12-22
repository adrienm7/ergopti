---
type: term
slug: compose-key
locale: en
title: Compose key
term: Compose key
aliases: [Multi key, Compose Character key]
category: input
demo: compose-key-demo
summary: A Compose key is a key that starts a short sequence of ordinary keys, such as Compose then ~ then n. The system turns the sequence into one special character like ñ.
description: What the Compose key is, where it comes from, how Linux defines its sequences, and how it differs from a dead key.
related_terms: [dead-key, altgr, keysym, xkb, modifier-key]
sources:
  - title: Compose(5) manual page
    url: https://www.x.org/releases/current/doc/man/man5/Compose.5.xhtml
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: en_US.UTF-8 Compose table
    url: https://www.x.org/releases/current/doc/libX11/i18n/compose/en_US.UTF-8.html
    publisher: X.Org Foundation
    accessed: 2026-12-21
  - title: Compose key
    url: https://en.wikipedia.org/wiki/Compose_key
    publisher: Wikipedia
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The Compose key does not change the next key the way a
[dead key](term:dead-key) does. It opens a short sequence instead. You press
Compose, release it, then type two or more ordinary keys, and the system
replaces the whole sequence with one character. Compose, `~`, `n` gives `ñ`;
Compose, `o`, `c` gives `©` in the common English table.

The idea comes from the Compose Character key that Digital Equipment
Corporation put on its LK201 keyboard in 1983. Today it lives mostly on Linux
and other systems that use the X Window System libraries. The `Compose` manual
page describes the file format: each line lists the input
[keysyms](term:keysym) and the result. You can add your own rules in
`~/.XCompose` and include the system table with `include "%L"`.

PC keyboards have no Compose key, so you pick one in the keyboard settings:
often the right Alt, the Menu key or Caps Lock, through an [XKB](term:xkb)
option. Windows and macOS do not offer a Compose key by default; third-party
tools add one.

Compose is easy to remember (`'` and `e` for `é`) but slower than a direct key
or a dead key, because every character costs at least three presses.

::demo{name="compose-key-demo"}
