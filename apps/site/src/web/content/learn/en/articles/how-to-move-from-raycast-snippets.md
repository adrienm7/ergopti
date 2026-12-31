---
type: article
slug: how-to-move-from-raycast-snippets
locale: en
title: How do you move your Raycast snippets to Ergoptia?
summary: Run Raycast’s Export Snippets command, then drop the file on Ergoptia’s import window. Keywords, dates, the clipboard, the selection and the cursor position come across. Arguments that ask for a value do not, nor do snippets without a keyword.
description: 'Move your Raycast snippets to Ergoptia: the command that exports them, what is imported, what is not, and why you can keep Raycast for the rest.'
category: text-expansion
sources:
  - title: Import from Raycast
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/raycast.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Raycast
    url: https://www.raycast.com/
    publisher: Raycast
    accessed: 2026-12-21
  - title: Raycast snippets
    url: https://manual.raycast.com/snippets
    publisher: Raycast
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
  - raycast export snippets
  - raycast snippets alternative
  - import raycast snippets
pages:
  - ergoptia-hotstrings
---

Only the snippets move. Raycast stays your launcher: the two apps do different jobs
and can run together.

## How do you export your snippets?

1. Open Raycast and run the command named Export Snippets.
2. Save the `.json` file.

Do not use the full export of Raycast’s settings: that file is encrypted, and
Ergoptia cannot read it. The steps in Ergoptia are the same for every tool: see
[how to import snippets](article:how-to-import-snippets).

## What comes across?

- The clipboard and its history, the selected text and the cursor position.
- Dates and times, with their format and their offset.
- A new unique identifier, and changes such as capitals or removed spaces.

Raycast expands a keyword as soon as it is typed, and the imported
[hotstring](term:hotstring) does the same.

## What stays behind?

An argument, which asks for a value before the text is written. A snippet inside
another one. A snippet with no keyword, which is only pasted from Raycast’s list.

## Should you turn off expansion in Raycast?

Yes, once you have checked the import. Otherwise both apps see the same keyword
and both may answer. The rest of Raycast is not affected.

## When is it better to keep Raycast’s snippets?

Keep them if your texts ask for values, or if you already use Raycast all day: its
free plan includes them. Ergoptia is worth the move for Linux
{{data:platforms.ergoptia.linux.badge}}, for corrections while you type, or for texts
that expand inside a word on Windows, which Raycast does not do.
