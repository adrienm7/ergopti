---
type: term
slug: snippet
locale: en
title: Snippet
term: Snippet
aliases: [code snippet, template, boilerplate]
category: text-expansion
summary: A snippet is a reusable block of text or code, often with placeholders, that you insert with a short abbreviation or a menu instead of typing it in full.
description: What a snippet is, how it differs from a simple hotstring, and how editors and text expanders handle placeholders and cursor position.
related_terms: [text-expansion, hotstring, abbreviation, trigger-character, autocorrection]
sources:
  - title: Snippets in Visual Studio Code
    url: https://code.visualstudio.com/docs/editing/userdefinedsnippets
    publisher: Microsoft
    accessed: 2026-12-21
  - title: Matches Basics
    url: https://espanso.org/docs/matches/basics/
    publisher: Espanso
    accessed: 2026-12-21
last_reviewed: 2026-12-21
---

A [hotstring](term:hotstring) usually swaps a word for a phrase. A snippet is
bigger: an email template, an HTML block, a loop in code. Visual Studio Code
describes snippets as "templates that make it easier to enter repeating code
patterns, such as loops or conditional-statements".

What makes a snippet more than plain text is its blanks:

- **Cursor position.** After the expansion, the cursor lands where you will
  type next. Espanso's documentation shows `:div` expanding to
  `<div></div>` with the cursor between the tags.
- **Tab stops and placeholders.** In VS Code, `$1`, `$2` mark places you
  jump to with Tab, and `${1:name}` pre-fills one with editable text.
- **Variables.** The date, the clipboard or the file name filled in when the
  snippet is inserted.

Code editors offer snippets from a menu or by completion. System-wide
[text expanders](term:text-expansion) offer them from an
[abbreviation](term:abbreviation), in every application. Ergoptia's personal
hotstrings can act as snippets: a template entry can place the cursor with
`{cursor}` and insert the clipboard or the date.

Snippets kept in another program can move there too: see [how to import
snippets](article:how-to-import-snippets).
