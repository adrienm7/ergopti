---
type: term
slug: keylayout-file
locale: en
title: .keylayout file
term: .keylayout file
aliases: [keylayout, macOS keyboard layout file, uchr XML]
category: operating-systems
demo: layout-format-viewer
summary: A .keylayout file is the XML file that describes a custom keyboard layout on macOS, mapping each virtual key code and modifier combination to the text it types.
description: What a macOS .keylayout file contains, where it is installed, and how Ergopti generates its ISO and ANSI versions.
related_terms: [ukelele, keycode, dead-key, klc-file, xkb, iso-keyboard]
sources:
  - title: 'Technical Note TN2056: Installable Keyboard Layouts'
    url: https://developer.apple.com/library/archive/technotes/tn2056/_index.html
    publisher: Apple Developer
    accessed: 2026-12-21
  - title: Ukelele
    url: https://software.sil.org/ukelele/
    publisher: SIL Global
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Apple's Technical Note TN2056 documents the format. It is an archived note,
but it is still the reference for these files. A `.keylayout` file is plain
XML, in UTF-8 or UTF-16, that the system compiles into its internal `uchr`
keyboard format.

Its main parts are:

- `<modifierMap>`, which says which combination of Shift, Option, Caps Lock
  and Command selects which table;
- `<keyMapSet>` and `<keyMap>`, the tables, where each `<key>` ties a
  virtual key code (`code`, a number) to an output or an action;
- `<actions>` and `<terminators>`, a small state machine used for
  [dead keys](term:dead-key). For example, Option+E can move to an "acute"
  state, and the next E then outputs `é`.

To install one, you put the file or a bundle in `~/Library/Keyboard Layouts/`
(for one user) or `/Library/Keyboard Layouts/` (for everyone), then log out and
back in. Most people edit these files with [Ukelele](term:ukelele) rather than
by hand.

The Ergopti generator (`packages/layout/generator`) writes several
`.keylayout` files and their bundle, including separate
[ISO](term:iso-keyboard) and [ANSI](term:ansi-keyboard) versions, because the
two boards have different keys. The same files are the starting point of its
[KLC](term:klc-file) and [XKB](term:xkb) converters. See the
[Ergopti installation page](page:ergopti-installation).
