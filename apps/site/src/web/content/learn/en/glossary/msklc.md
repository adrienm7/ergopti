---
type: term
slug: msklc
locale: en
title: MSKLC
term: Microsoft Keyboard Layout Creator
aliases: [MSKLC, Keyboard Layout Creator]
category: operating-systems
summary: Microsoft Keyboard Layout Creator, or MSKLC, is a free Microsoft program for Windows that creates or changes keyboard layouts and packages them for installation.
description: What Microsoft Keyboard Layout Creator does, what it produces, and what it cannot do.
related_terms: [klc-file, ukelele, virtual-key-code, dead-key, keyboard-layout]
sources:
  - title: Microsoft Keyboard Layout Creator 1.4
    url: https://www.microsoft.com/en-us/download/details.aspx?id=102134
    publisher: Microsoft
    accessed: 2026-12-21
  - title: Windows keyboard layouts
    url: https://learn.microsoft.com/en-us/globalization/windows-keyboard-layouts
    publisher: Microsoft Learn
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

MSKLC lets you choose the characters each key gives, with and without Shift
and [AltGr](term:altgr), and set up [dead keys](term:dead-key), without
writing code. Microsoft's download page lists four uses:
design a layout from scratch, start from an existing layout, edit an existing
`.KLC` file, and package layouts for deployment and installation. The current
download is version 1.4, published on 15 July 2024. Microsoft's list of
Windows keyboard layouts links to the same download.

Its working file is the [KLC file](term:klc-file). The package it builds is
what lets other people install the layout on their own Windows computer.

MSKLC only changes what each key types. It does not add
[tap-hold](term:tap-hold) keys, [layers](term:layer) beyond the usual shift
levels, or [hotstrings](term:hotstring); tools such as
[AutoHotkey](term:autohotkey) or [kanata](term:kanata) do that while they run.
On macOS, [Ukelele](term:ukelele) plays a similar role for
[.keylayout files](term:keylayout-file).

Ergopti does not depend on MSKLC to build its Windows files: its own generator
writes the KLC source and the keyboard DLLs.
