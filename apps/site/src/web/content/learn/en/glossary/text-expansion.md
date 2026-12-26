---
type: term
slug: text-expansion
locale: en
title: Text expansion
term: Text expansion
aliases: [text expander, text replacement, auto-text, typing shortcuts]
category: text-expansion
demo: hotstring-demo
summary: Text expansion is the technique of typing a short abbreviation and letting software replace it with longer text, such as an address, a signature or a common phrase.
description: What text expansion is, how it works, which tools offer it on Windows, macOS and Linux, and its limits.
related_terms: [hotstring, abbreviation, snippet, autocorrection, trigger-character]
sources:
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-22
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac
    publisher: Apple
    accessed: 2026-12-22
  - title: Getting Started
    url: https://espanso.org/docs/
    publisher: Espanso
    accessed: 2026-12-22
last_reviewed: 2026-12-22
---

Text expansion saves keystrokes on things you type again and again. A text
expander runs in the background, keeps the last characters you typed, and
when they match an [abbreviation](term:abbreviation) it deletes them and types
the expansion.

The same idea appears under many names:

| Tool                          | Name              | Systems                                                                                                          |
| ----------------------------- | ----------------- | ---------------------------------------------------------------------------------------------------------------- |
| macOS and iOS settings        | Text Replacements | Apple devices                                                                                                    |
| [AutoHotkey](term:autohotkey) | hotstrings        | Windows                                                                                                          |
| Espanso                       | matches           | Windows, macOS, Linux                                                                                            |
| QMK firmware                  | autocorrect       | inside the keyboard                                                                                              |
| Ergoptia                      | hotstrings        | Windows, macOS, Linux {{data:platforms.ergoptia.linux.badge}}, Android {{data:platforms.ergoptia.android.badge}} |

Expansions can be static (fixed text) or dynamic. Espanso's variables and
AutoHotkey's actions can insert the current date or run a command. Ergoptia's
templates can insert the clipboard, the date or a key sequence.

Limits are worth knowing. Software expanders type the expansion by simulating
key presses or by pasting it, and every abbreviation is one more thing to
learn. A [hotstring](term:hotstring) that collides with a real word
expands by accident, which is why [trigger characters](term:trigger-character)
exist.

See [what is a hotstring](article:what-is-a-hotstring) for a longer guide, and
[Ergoptia hotstrings](page:ergoptia-hotstrings) for one implementation.

::demo{name="hotstring-demo"}
