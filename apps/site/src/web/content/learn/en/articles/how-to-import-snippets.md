---
type: article
slug: how-to-import-snippets
locale: en
title: How do you import snippets from another text expander?
summary: Ergoptia reads exports from other text expanders and turns them into your personal hotstrings. You drop a file or folder, check a preview, then confirm. What it cannot reproduce, such as fill-in forms and scripts, is listed with the reason and left out.
description: Move your snippets from TextExpander, Espanso, Alfred, Raycast, AutoHotkey and other tools into Ergoptia. What is imported and what is left out.
category: text-expansion
sources:
  - title: Importing from another app
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/README.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Hotstring import
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/design/hotstring-import.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: List of import sources
    url: https://github.com/adrienm7/ergopti/blob/dev/packages/features/hotstrings/catalog/common/import_sources.json
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Alfred
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/alfred.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Raycast
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/raycast.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from TextExpander
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/textexpander.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Espanso
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/espanso.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Text Blaze
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/textblaze.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Beeftext
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/beeftext.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from AutoHotkey
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autohotkey.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from macOS Text Replacements
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/macos_text_replacements.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from AutoCorrect lists
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autocorrect.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from AutoKey
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/autokey.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Circut
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/circut.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from a spreadsheet
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/csv.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from aText
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/atext.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Typinator
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/typinator.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from PhraseExpress
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/phraseexpress.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Breevy
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/breevy.md
    publisher: Ergopti
    accessed: 2026-12-22
  - title: Import from Rocket Typist
    url: https://github.com/adrienm7/ergopti/blob/dev/docs/guides/import/rockettypist.md
    publisher: Ergopti
    accessed: 2026-12-22
last_reviewed: 2026-12-22
related_terms:
  - hotstring
  - snippet
  - text-expansion
  - trigger-character
related:
  - article:what-is-a-hotstring
  - article:how-to-import-key-remaps
keywords:
  - import snippets
  - switch from textexpander
  - switch from espanso
  - migrate text expander
pages:
  - ergoptia-hotstrings
---

Ergoptia imports the snippets of other text expanders into your personal
[hotstrings](term:hotstring). It does so on Windows, macOS and Linux
{{data:platforms.ergoptia.linux.badge}}.

## How does the import work?

Open the tray menu, then Hotstrings, Personal, and the entry that imports from
another application. The hotstring editor has an import button too. Drop files
or whole folders, or paste the text of an export.

A preview comes before anything is written. It shows new triggers, triggers you
already have with the same text, and conflicts. For each conflict you keep
yours, replace it, or import the new one under another trigger. It also lists
what is left out and why, and the lines it could not read. You can take the
whole import back while the editor is open; hotstrings you changed since then
stay as you made them.

The same import runs from a copy of the source code with Node.js:
`npm run migrate`. It previews and writes nothing unless you add `--write`, and
`--undo` reverts the last import. A written import keeps a backup of your
hotstring file.

## Which tools can you import from?

| Tool                                                                     | System                  | What you give the importer                                |
| ------------------------------------------------------------------------ | ----------------------- | --------------------------------------------------------- |
| [Alfred](article:how-to-move-from-alfred-snippets)                       | macOS                   | A `.alfredsnippets` export, or the snippets folder        |
| [Raycast](article:how-to-move-from-raycast-snippets)                     | macOS, Windows          | The `.json` file of "Export Snippets"                     |
| [TextExpander](article:how-to-move-from-textexpander)                    | macOS, Windows          | A `.textexpander` export, a group as CSV, or printed HTML |
| [Espanso](article:how-to-move-from-espanso)                              | Windows, macOS, Linux   | The `match` folder                                        |
| [Text Blaze](article:how-to-move-from-text-blaze)                        | Browser, Windows, macOS | The `.json` export of your folders                        |
| Beeftext                                                                 | Windows                 | `comboList.json`                                          |
| [AutoHotkey](article:how-to-move-from-autohotkey)                        | Windows                 | Your `.ahk` script                                        |
| [macOS Text Replacements](article:how-to-import-macos-text-replacements) | macOS                   | The "Text Substitutions.plist" file                       |
| LibreOffice and Office AutoCorrect                                       | Windows, macOS, Linux   | The `acor_*.dat` file, or a list exported by a Word macro |
| AutoKey                                                                  | Linux                   | The `~/.config/autokey/data` folder                       |
| Circut                                                                   | macOS                   | Your `.circutprofile` file                                |
| Any spreadsheet                                                          | All                     | A CSV or TSV file with a trigger and a replacement column |
| aText, Typinator, PhraseExpress, Rocket Typist, Breevy                   | See below               | A table or export file                                    |

## What is kept from your old tool?

A folder or group usually becomes a category. Placeholders that Ergoptia has an
equivalent for are translated: the clipboard, the cursor position, dates, times
and special keys, depending on the tool. A date format with no exact match is
approximated or dropped, and the preview flags it. How a trigger fires is kept
where the two tools allow it: at once, or after a space or punctuation.

## What is left out?

Anything that asks you for a value, runs code, or nests another snippet cannot
be reproduced: forms and fill-ins, scripts, and references to other snippets.
Pictures are left out, and so are regular-expression triggers. Nothing is
dropped silently: the preview lists each entry with its reason.

## What should you know about aText, Typinator, PhraseExpress, Rocket Typist and Breevy?

The importer's tests use sample files written for them, not exports made by
these tools, and the export steps have not been checked against their current
versions. Their formats may also be only partly documented. Read the preview
carefully before you confirm.

- **aText**: export the items as CSV and pick "aText" as the format. Its
  placeholders are not published, so text imports as written, braces included.
- **Typinator**: export a set as tab-delimited text or CSV, not as its own
  `.tyset` bundle, and pick "Typinator" as the format.
- **PhraseExpress**: its database layout is not published. Copy the autotext and
  phrase columns into a spreadsheet with the header
  `autotext,phrase,description,folder`, save it as CSV and pick
  "PhraseExpress".
- **Rocket Typist**: drag your folder or snippets to the Finder to get
  `.rtfolder` or `.rockettypist` files.
- **Breevy**: give the importer your `.bvy` library. Its trigger key has no
  equivalent, so snippets that rely on it are flagged.

## What if your file is not recognized?

The importer then shows a structure report: key names, element names, and row
and column counts. It never includes a trigger, a text or a value, so you can
send it to ask for the format.
