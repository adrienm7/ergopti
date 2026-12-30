---
type: article
slug: how-to-move-from-espanso
locale: en
title: How do you move from Espanso to Ergoptia?
summary: 'Drop Espanso’s match folder on Ergoptia’s import window: there is nothing to export. Triggers, dates, the clipboard and the cursor position come across. Forms, scripts, regular expressions and rules for one application do not.'
description: 'Move your Espanso matches to Ergoptia: which folder to give, what is imported, what is not, and when it is better to keep Espanso.'
category: text-expansion
sources:
  - title: Import from Espanso
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/espanso.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Espanso
    url: https://espanso.org/
    publisher: Espanso
    accessed: 2026-12-21
  - title: Install Espanso
    url: https://espanso.org/install/
    publisher: Espanso
    accessed: 2026-12-21
last_reviewed: 2026-12-24
related_terms:
  - hotstring
  - snippet
  - text-expansion
related:
  - article:how-to-import-snippets
  - article:what-is-a-hotstring
keywords:
  - espanso alternative
  - switch from espanso
  - import espanso matches
pages:
  - ergoptia-hotstrings
---

Espanso keeps its abbreviations in text files, so Ergoptia can read them as they
are and turn them into [hotstrings](term:hotstring). Your files are not changed.

## Where is the folder to give?

It is the folder named `match`. Drop it whole: every `.yml` file inside it, and
inside its sub-folders, is read.

- Windows: `%APPDATA%\espanso\match`
- macOS: `~/Library/Application Support/espanso/match`
- Linux {{data:platforms.ergoptia.linux.badge}}: `~/.config/espanso/match`

If you moved it, the command `espanso path` prints where it is. The steps in
Ergoptia are the same for every tool: see
[how to import snippets](article:how-to-import-snippets).

## What comes across?

- One or several triggers for the same text, and the choice to wait for the end
  of a word.
- The cursor position, dates with their format and offset, the clipboard, random
  choices and global variables.
- Bodies in HTML or Markdown, as plain text.
- The files and folders, which become categories.

Espanso replaces a trigger as soon as it is typed, even inside a word, unless you
ask for a whole word. The imported hotstrings behave the same way.

## What stays behind?

Regular expressions, forms, choices, shell commands, scripts, pictures and
matches inside other matches. Rules for one application are not kept, and
Ergoptia applies its own rules for capitals. The preview lists each case.

## When is it better to keep Espanso?

Keep it if your work relies on forms or scripts inside a text, or on the packages
shared on Espanso Hub. It is free, open source and runs on the same three
systems. Ergoptia brings something else: a settings window, corrections and
[tap-holds](term:tap-hold) in the same app. If you try both, turn one of them off
first, or each trigger could fire twice.
