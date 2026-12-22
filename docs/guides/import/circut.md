<!-- docs/guides/import/circut.md -->

# Import from Circut (macOS)

## Export

Drop your `.circutprofile` file (it lives in the folder you chose for
Circut's profile, iCloud Drive or Dropbox for instance) on the import dialog.

## What is imported

- `trigger` and `keywords`, `{cursor}`, `{clipboard}` and its case filters, `{date}` and `{time}` with a style, a pattern and an offset (`{date+3d:d MMMM}`), `{random:1-10}`, `{uuid}`, `{{` and `}}`.
- A circut expanded from the palette only imports to fire after a space or punctuation.
- A disabled circut, or a draft that has a trigger, arrives turned off.

## What is not imported

- `{password:N}` and the filters Ergoptia has not (`words`, `euros`…).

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
