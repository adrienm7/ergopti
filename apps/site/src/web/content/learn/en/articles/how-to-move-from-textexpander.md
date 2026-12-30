---
type: article
slug: how-to-move-from-textexpander
locale: en
title: How do you move from TextExpander to Ergoptia?
summary: Export each TextExpander group, then drop the files on Ergoptia’s import window. Texts, dates, the clipboard and the cursor position come across. Fill-in forms, scripts, pictures and sharing with a team do not.
description: 'Move your TextExpander snippets to Ergoptia: how to export a group, what is imported, what is not, and when it is better to keep TextExpander.'
category: text-expansion
sources:
  - title: Import from TextExpander
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/textexpander.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: TextExpander
    url: https://textexpander.com/
    publisher: TextExpander
    accessed: 2026-12-21
  - title: TextExpander pricing
    url: https://textexpander.com/pricing
    publisher: TextExpander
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
  - textexpander alternative
  - switch from textexpander
  - import textexpander snippets
pages:
  - ergoptia-hotstrings
---

TextExpander exports one group at a time. Each file you drop on Ergoptia becomes a
category of [hotstrings](term:hotstring).

## How do you export your snippets?

- In the web app or the desktop app of TextExpander 6 and later, open the
  import and export page, then download each group. The file ends in
  `.textexpander`. A shared group needs the right to edit it.
- A group can also be exported as CSV. A CSV does not say where it comes from, so
  set its format to TextExpander in the import window.
- Older versions keep everything in
  `~/Library/Application Support/TextExpander/Settings.textexpander`.

The steps in Ergoptia are the same for every tool: see
[how to import snippets](article:how-to-import-snippets).

## What comes across?

- The group, as a category.
- The clipboard, the cursor position and special keys.
- Dates and times, with their format and their shift, such as seven days later.
- A snippet that is case-sensitive stays so.

## What stays behind?

Fill-in forms, snippets inside other snippets, pictures, and everything that runs
code: AppleScript, shell and JavaScript. A snippet that adapts to capitals is
flagged, because Ergoptia applies its own rules.

## When is it better to keep TextExpander?

Keep it if a team shares its texts, if you need forms, or if you want the same snippets
on an iPhone or an iPad: Ergoptia has none of the three. Ergoptia suits one person who
writes on Windows, macOS or Linux {{data:platforms.ergoptia.linux.badge}} and wants a
free app. Keep your exported files: they are a backup if you change your mind.
