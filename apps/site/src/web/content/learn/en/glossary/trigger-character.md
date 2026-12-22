---
type: term
slug: trigger-character
locale: en
title: Trigger character
term: Trigger character
aliases: [ending character, end character, terminator, expansion key]
category: text-expansion
demo: hotstring-demo
summary: A trigger character is the character that tells a text expander the abbreviation is finished and may now expand. It can be a space, a punctuation mark or a dedicated key like ★.
description: What a trigger character is, the difference between ending characters and a dedicated trigger key, and how they prevent false expansions.
related_terms: [hotstring, abbreviation, text-expansion, magic-key, autocorrection]
sources:
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A text expander needs to know when you have finished typing an
[abbreviation](term:abbreviation). If `ty` expanded at once, you could never
type "type". The trigger character solves this.

There are three common designs:

- **Ending characters.** The abbreviation expands only when followed by a word
  separator. AutoHotkey's defaults are `-()[]{}':;"/\,.?!`, Enter, Space and
  Tab. The separator is typed after the expansion.
- **A prefix.** Espanso's documentation writes its examples with a leading
  colon, such as `:now`, a form that normal words never take.
- **A dedicated key.** A character you would never type in normal text ends the
  abbreviation. It is unambiguous and is not typed itself.

[Ergoptia](page:ergoptia-hotstrings) uses the third design for its abbreviations:
the ★ key, a configurable character that defaults to ★ on the Ergopti layout,
« ù » on AZERTY and « ; » on QWERTY. `pls★` gives "please". The site describes
it as firing "without any ambiguity", with no risk of clashing with normal
typing. Its autocorrections, by contrast, wait for an ordinary ending
character.

Some hotstrings need no trigger at all and fire as soon as the last character
arrives (AutoHotkey's `*` option).

::demo{name="hotstring-demo"}
