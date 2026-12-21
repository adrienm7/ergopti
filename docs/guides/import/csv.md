<!-- docs/guides/import/csv.md -->

# Import from Any spreadsheet (CSV / TSV)

## Export

Save a table with a trigger column and a replacement column, with or
without a header row (trigger, abbreviation, keyword, shortcut… and output,
replacement, text, expansion…), and optional label and category columns.
Comma, semicolon, tab or pipe separators, UTF-8, UTF-16 or Windows-1252.

## What is imported

- Every row; a `category` column such as `Work/Mail` makes nested categories.
- The apostrophe a spreadsheet adds before `=`, `+`, `-`, `@` or a digit (`'+33…`) is removed, and the rows are listed.

## What is not imported

- Nothing is guessed: braces stay braces, no placeholder is translated.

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
