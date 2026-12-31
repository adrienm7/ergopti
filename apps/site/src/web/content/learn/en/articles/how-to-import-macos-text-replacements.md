---
type: article
slug: how-to-import-macos-text-replacements
locale: en
title: How do you import the text replacements of macOS?
summary: Select your text replacements in System Settings, drag them to the desktop, then drop the file macOS writes on Ergoptia’s import window. Every shortcut and its text come across, and nothing is lost.
description: 'Import the text replacements of macOS into Ergoptia: how to get them out of System Settings, what changes, and when the ones of macOS are enough.'
category: text-expansion
sources:
  - title: Import from macOS Text Replacements
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/macos_text_replacements.md
    publisher: Ergopti
    accessed: 2026-12-24
  - title: Replace text and punctuation in documents on Mac
    url: https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac
    publisher: Apple
    accessed: 2026-12-21
last_reviewed: 2026-12-24
related_terms:
  - hotstring
  - text-expansion
related:
  - article:how-to-import-snippets
  - article:what-is-a-hotstring
keywords:
  - export mac text replacements
  - mac text replacements not working
  - macos text replacements alternative
pages:
  - ergoptia-hotstrings
---

macOS can already replace a few letters with a text. Ergoptia can take these
replacements over as [hotstrings](term:hotstring), so that you do not type them again.

## How do you get them out of macOS?

1. Open System Settings, then Keyboard and Text Replacements.
2. Select the replacements, or all of them with Command and A.
3. Drag the selection to the desktop. macOS writes a file named
   `Text Substitutions.plist`.

Drop that file on Ergoptia’s import window. The next steps are the same for every
tool: see [how to import snippets](article:how-to-import-snippets).

## What comes across?

Everything: these replacements are plain text. They act after a space or a
punctuation mark, as they do on macOS. A replacement without a shortcut is only
listed, since nothing could start it.

## What do you gain?

Apple says that its replacements are not available in all applications. Ergoptia’s do
not depend on the application you write in. A text can also hold a date, the clipboard
or the cursor position, which the ones of macOS cannot.

## Should you delete those of macOS?

Turn them off or delete them once you have checked the import, or both could answer.
Keep them if you also use them on an iPhone or an iPad: Ergoptia has no version for
either.

## When are those of macOS enough?

For a few short texts in Apple’s own applications, they are enough: nothing to
install, and they follow you to your other Apple devices through iCloud.
