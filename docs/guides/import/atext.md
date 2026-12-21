<!-- docs/guides/import/atext.md -->

# Import from aText (macOS, Windows)

## Export

1. In aText, select the snippets or groups to move.
2. Right-click > **Export selected items** and pick **CSV**.
3. In the import dialog, set the file's format to « aText ».

aText can also export a « macOS Text Substitutions » property list: that
file imports as macOS Text Replacements.

## What is imported

- Each row's keyword and expansion; the file name becomes the category.

## What is not imported

- aText does not publish its placeholder syntax: the text imports as written,
  braces included. Check the snippets that used a placeholder in the preview.
- aText's own `.atext` and JSON files (their structure is not published).

Everything not imported is listed in the preview with its reason; nothing is
dropped silently.

## Import

- **In Ergoptia:** tray menu > Hotstrings > Personal > **Importer depuis une
  autre application…** (or the « Importer… » button of the hotstring
  editor). Drop the files or folders, check the preview, confirm. « Annuler
  l'import » takes the whole import back.
- **Without the application:** from a checkout of the repository,
  `npm run migrate -- <file or folder>` previews, add `--write` to import and
  `npm run migrate -- --undo` to undo (see [the overview](README.md)).
