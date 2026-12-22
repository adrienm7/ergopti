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
    accessed: 2026-12-22
  - title: VT220 Programmer Reference Manual, chapter 3
    url: https://vt100.net/docs/vt220-rm/chapter3.html
    publisher: Digital Equipment Corporation, via VT100.net
    accessed: 2026-12-22
  - title: xkeyboard-config(7) manual page
    url: https://manpages.debian.org/unstable/xkb-data/xkeyboard-config.7.en.html
    publisher: Debian manpages
    accessed: 2026-12-22
  - title: WinCompose README
    url: https://raw.githubusercontent.com/samhocevar/wincompose/master/README.md
    publisher: WinCompose on GitHub
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

The Compose key does not change the next key the way a
[dead key](term:dead-key) does. It opens a short sequence instead. You press
Compose, release it, then type two or more ordinary keys, and the system
replaces the whole sequence with one character. Compose, `~`, `n` gives `ñ`;
Compose, `o`, `c` gives `©` in the common English table.

Digital Equipment Corporation's VT220 terminal already had a Compose Character
key, which started such a sequence. Today it lives mostly on Linux
and other systems that use the X Window System libraries. The `Compose` manual
page describes the file format: each line lists the input
[keysyms](term:keysym) and the result. You can add your own rules in
`~/.XCompose` and include the system table with `include "%L"`.

Most PC keyboards have no Compose key, so you pick one in the keyboard settings:
often the right Alt, the Menu key or Caps Lock, through an [XKB](term:xkb)
option. On Windows, a third-party tool such as WinCompose adds one.

Compose is easy to remember (`'` and `e` for `é`) but slower than a direct key
or a dead key, because every character costs at least three presses.

::demo{name="compose-key-demo"}
