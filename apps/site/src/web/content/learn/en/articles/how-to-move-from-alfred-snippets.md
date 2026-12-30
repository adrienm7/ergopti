---
type: article
slug: how-to-move-from-alfred-snippets
locale: en
title: How do you move your Alfred snippets to Ergoptia?
summary: Export each collection from Alfred, or drop its snippets folder on Ergoptia’s import window. Keywords, dates, the clipboard and the cursor position come across. A snippet inside another one does not, nor does a snippet without a keyword.
description: 'Move your Alfred snippets to Ergoptia: how to export a collection, what is imported, what is not, and why you can keep Alfred for the rest.'
category: text-expansion
sources:
  - title: Import from Alfred
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/alfred.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Alfred
    url: https://www.alfredapp.com/
    publisher: Alfred
    accessed: 2026-12-21
  - title: Alfred Powerpack
    url: https://www.alfredapp.com/powerpack/
    publisher: Alfred
    accessed: 2026-12-21
  - title: Snippets and text expansion
    url: https://www.alfredapp.com/help/features/snippets/
    publisher: Alfred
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
  - alfred snippets export
  - alfred snippets alternative
  - import alfredsnippets
pages:
  - ergoptia-hotstrings
---

Only the snippets move. Alfred stays the launcher of your Mac: the two apps do
different jobs and can run together.

## How do you export your collections?

1. Open Alfred’s preferences, then Features and Snippets.
2. Right-click a collection in the list on the left and choose to export it.
3. Save the `.alfredsnippets` file, and do the same for each collection.

You can also skip the export and drop this folder on the import window:
`~/Library/Application Support/Alfred/Alfred.alfredpreferences/snippets`. If your
preferences are synced elsewhere, use the `snippets` folder found there. The steps
in Ergoptia are the same for every tool: see
[how to import snippets](article:how-to-import-snippets).

## What comes across?

- Each collection, as a category, with its prefix and suffix added to every
  keyword.
- The clipboard and its history, with changes such as capitals.
- The cursor position, dates, times and date calculations, and random values.

A snippet that expands on its own still does, as soon as its keyword is typed. The
others wait for a space or a punctuation mark.

## What stays behind?

A snippet inside another one, and a snippet with no keyword, which only Alfred’s
own window can use. The short, medium, long and full date styles become Ergoptia’s
usual date format, and the preview flags them.

## Should you turn off expansion in Alfred?

Yes, once you have checked the import. Otherwise both apps see the same keyword
and both may answer. The rest of Alfred is not affected.

## When is it better to keep Alfred’s snippets?

Keep them if you work only on a Mac, already own the Powerpack and like to search
your texts from Alfred’s window. Ergoptia is worth the move for the same
[hotstrings](term:hotstring) on Windows and Linux {{data:platforms.ergoptia.linux.badge}},
or for corrections while you type.
