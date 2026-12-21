<!-- docs/guides/import/autokey.md -->

# Import from AutoKey (Linux)

## Export

Nothing to export: drag `~/.config/autokey/data` (or one folder in it) onto the import dialog.

## What is imported

- Phrases and their abbreviations, with « trigger immediately », « trigger inside a word » and « ignore case ».
- Folders become categories; `<cursor>` and `<date format="…">`.

## What is not imported

- Scripts (`.py`), `<script>`, `<file>`, `<system>` macros, phrases bound to a hotkey only.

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
