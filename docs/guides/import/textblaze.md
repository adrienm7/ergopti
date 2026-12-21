<!-- docs/guides/import/textblaze.md -->

# Import from Text Blaze (browser, Windows, macOS)

## Export

1. Open the Text Blaze dashboard > your avatar > **Import/Export**.
2. Export one folder or **Export all folders** (a `.json` file).

## What is imported

- The folder becomes the category.
- `{clipboard}`, `{cursor}`, `{key: enter}` and the other keys, `{time: FORMAT; shift=…}` (Moment.js formats such as `YYYY-MM-DD`, `dddd`, `Do`).

## What is not imported

- Forms (`{formtext}`, `{formmenu}`…), `{import: …}`, formulas `{=…}` and conditions.
- Text Blaze does not publish its export's fields: if a file is not read, the dialog shows a structure report to send.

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
