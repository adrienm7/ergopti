---
type: term
slug: autocorrection
locale: en
title: Autocorrection
term: Autocorrection
aliases: [autocorrect, auto-correct, AutoCorrect]
category: text-expansion
demo: hotstring-demo
summary: Autocorrection is the automatic replacement of a typing mistake, such as teh, with the intended word, such as the, as soon as you finish the word.
description: What autocorrection is, how list-based autocorrection differs from spell-check suggestions, and how QMK, AutoHotkey and Ergoptia do it.
related_terms: [hotstring, text-expansion, abbreviation, trigger-character, snippet]
sources:
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac
    publisher: Apple
    accessed: 2026-12-21
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Autocorrect
    url: https://docs.qmk.fm/features/autocorrect
    publisher: QMK Firmware
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

Autocorrection fixes a word behind you. The simplest kind is a list of known
mistakes and their fixes, checked as you type: `teh` becomes "the", Apple's own
example. Other systems add dictionaries and suggestions, which guess the word you meant
instead of looking it up in a fixed list.

List-based autocorrection is a special case of
[text expansion](term:text-expansion), where the
[abbreviation](term:abbreviation) is the typo:

- macOS Text Replacements can hold your own typo fixes.
- AutoHotkey's documentation links to an AutoCorrect script of about 4,700
  common English misspellings, built from Wikipedia's lists.
- QMK's Autocorrect runs inside the keyboard. It keeps a small buffer of recent
  key presses and, when the buffer ends in a known typo, sends keystrokes to
  fix it.

The main risk is a typo that is also a real word, or a part of one. Espanso's
documentation shows why rules usually fire on whole words only: `ther` →
"there" would also turn "other" into "othere".

[Ergoptia](page:ergoptia-hotstrings) ships autocorrections for French and
English on Windows, macOS and Linux {{data:platforms.ergoptia.linux.badge}}, such as English contractions with a
typographic apostrophe (`i'm` gives "I’m"). They wait for an ordinary ending
character, while its abbreviations end with ★.

::demo{name="hotstring-demo"}
