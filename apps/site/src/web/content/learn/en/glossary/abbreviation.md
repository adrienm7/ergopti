---
type: term
slug: abbreviation
locale: en
title: Abbreviation
term: Abbreviation
aliases: [trigger, shorthand, short form]
category: text-expansion
demo: hotstring-demo
summary: In text expansion, an abbreviation is the short string you type, such as btw, that a text expander replaces with its longer expansion, such as by the way.
description: What an abbreviation is in text expansion, how to choose good ones, and how they avoid clashing with real words.
related_terms: [hotstring, trigger-character, text-expansion, snippet, autocorrection]
sources:
  - title: Hotstrings
    url: https://www.autohotkey.com/docs/v2/Hotstrings.htm
    publisher: AutoHotkey
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-21
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac
    publisher: Apple
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

The abbreviation is the part you type; the expansion is what you get. AutoHotkey
calls it the "triggering abbreviation", Espanso calls it the "trigger", and
macOS calls it the text to replace.

A good abbreviation is short, easy to remember and never a real word. If it is
a real word, you will expand it by accident. Espanso's documentation gives a
typo example: a rule for `ther` would also turn "other" into "othere", unless
the rule fires only on whole words.

Ways to keep abbreviations safe:

- Use letter groups your language never writes, such as `smth` or `kbd`.
- End them with a dedicated [trigger character](term:trigger-character), so
  even a real word can be an abbreviation (`w★` gives "with").
- Restrict them to whole words, the default in AutoHotkey.

Many abbreviations follow the habits of chat and note-taking: `asap`, `imo`,
`idk`. [Ergoptia](page:ergoptia-hotstrings) ships such English abbreviations
ending with ★ (`asap★`, `imo★`, `idk★` for "I don't know"), and lets you add
your own.

::demo{name="hotstring-demo"}
