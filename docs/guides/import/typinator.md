<!-- docs/guides/import/typinator.md -->

# Import from Typinator (macOS, Windows)

## Export

1. Open the Typinator window and select a set.
2. Action menu > **Export…** and choose **tab-delimited text** (or CSV).
3. In the import dialog, set the file's format to « Typinator ».

The `.tyset` bundle is Typinator's own format: export text instead.

## What is imported

- The set becomes the category.
- `{clip}` (the clipboard), `{tab}`, `{return}`, the date markers `{YYYY}` `{YY}` `{MM}` `{M}` `{DD}` `{D}` `{NN}` `{hh}` `{mm}` `{ss}`.

## What is not imported

- Input fields `{{?…}}`, nested abbreviations `{"…"}`, functions and scripts `{/…}`.
- Typinator's regular-expression sets.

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
