---
type: term
slug: klc-file
locale: en
title: KLC file
term: KLC file
aliases: [.klc, Keyboard Layout Creator file, MSKLC source file]
category: operating-systems
demo: layout-format-viewer
summary: A KLC file is the source file of a Windows keyboard layout that Microsoft Keyboard Layout Creator reads, edits and builds into an installable layout.
description: What a .klc file holds, how MSKLC uses it, and how the Ergopti generator writes one for Windows.
related_terms: [msklc, virtual-key-code, scancode, dead-key, keylayout-file, xkb]
sources:
  - title: Microsoft Keyboard Layout Creator 1.4
    url: https://www.microsoft.com/en-us/download/details.aspx?id=102134
    publisher: Microsoft
    accessed: 2026-12-21
  - title: Keyboard Input Overview
    url: https://learn.microsoft.com/en-us/windows/win32/inputdev/about-keyboard-input
    publisher: Microsoft Learn
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A Windows [keyboard layout](term:keyboard-layout) is installed as a compiled
keyboard file. The KLC file is the readable source behind it. Microsoft's
download page for [MSKLC](term:msklc) says the tool can start a layout from
scratch or from an existing one, edit an existing `.KLC` file, and package
the result for installation.

For each key, a KLC file ties together the three things Windows needs: the
[scancode](term:scancode) of the physical position, the
[virtual-key code](term:virtual-key-code) the layout gives it, and the
characters it types on each [shift level](term:shift-level) (plain, Shift,
[AltGr](term:altgr) and so on). It also lists the
[dead keys](term:dead-key) and the characters they combine into.

The Ergopti repository does not hand-write its KLC file. Its layout generator
(`packages/layout/generator`) converts the layout into a KLC file and keyboard
DLL sources, and a DLL writer builds the x86, x64, ARM64 and WOW64 files and
their installer on any operating system. You can install the result from the
[Ergopti installation page](page:ergopti-installation).

The macOS and Linux counterparts are the
[.keylayout file](term:keylayout-file) and the [XKB](term:xkb) symbols file.
