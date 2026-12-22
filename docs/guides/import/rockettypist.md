<!-- docs/guides/import/rockettypist.md -->

# Import from Rocket Typist (macOS)

## Export

1. In Rocket Typist, select a folder or snippets.
2. Drag them to the Finder (or use the import/export commands): you get `.rtfolder` or `.rockettypist` files.

## What is imported

- The folder title becomes the category.
- `%clipboard%`, `%cursor%`, `%specialKey:…%`, and `%date:…%` with its day offset (its named length becomes Ergoptia's default format, flagged in the preview).

## What is not imported

- Text fields, options and other inputs, `%snippet:…%`, JavaScript snippets.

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
