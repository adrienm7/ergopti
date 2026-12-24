---
type: term
slug: kanata
locale: en
title: Kanata
term: Kanata
aliases: [kanata keyboard remapper]
category: operating-systems
summary: Kanata is a free, cross-platform program for Windows, macOS and Linux that remaps a normal keyboard in software and adds layers, tap-hold keys and other firmware-like features.
description: What the kanata key remapper does, which systems it runs on, and how it compares with keyboard firmware such as QMK.
related_terms: [key-remapping, tap-hold, layer, qmk, karabiner-elements, autohotkey]
sources:
  - title: jtroo/kanata
    url: https://github.com/jtroo/kanata
    publisher: GitHub
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Kanata runs on the computer, between the keyboard and the rest of the system.
It reads each key press, applies your configuration, and sends new key events.
Its README lists "multiple layers of key functionality" and advanced
behaviors such as [tap-hold](term:tap-hold), macros and Unicode output. That
makes it a way to get many features of [QMK](term:qmk) or [ZMK](term:zmk)
firmware on a laptop or any keyboard that cannot be reflashed.

It is written in Rust, and its configuration is a human-readable text file
(the samples use the `.kbd` extension). The README names kmonad, a similar
tool written in Haskell, as its inspiration.

Each system needs its own setup. On Linux, kanata needs permission to open
input device files under `/dev`. On macOS, you first install the Karabiner
driver. On Windows, an optional build works with the Interception driver.

Kanata changes what keys send; it does not replace your
[keyboard layout](term:keyboard-layout). The two can be combined, for example
[home-row mods](term:home-row-mods) in kanata on top of a layout installed in
the system. Other software options include
[AutoHotkey](term:autohotkey) on Windows and
[Karabiner-Elements](term:karabiner-elements) on macOS. The Ergoptia app does
similar work with its own drivers; see [Ergoptia](page:ergoptia).

It can also read a kanata configuration, as [How to move key
remaps](article:how-to-import-key-remaps) explains.
