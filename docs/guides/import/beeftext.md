<!-- docs/guides/import/beeftext.md -->

# Import from Beeftext (Windows)

## Export

Nothing to export: drag `%APPDATA%\beeftext\comboList.json` onto the import
dialog (Beeftext's **Export** writes the same file elsewhere).

## What is imported

- Groups become categories; disabled combos are listed, not imported.
- `#{clipboard}`, `#{cursor}`, `#{date}`, `#{time}`, `#{dateTime}` and `#{dateTime:offset:format}`, `#{key:enter:N}`, `#{delay:ms}`.
- Beeftext replaces a keyword as soon as it is typed; loose matching fires inside words. The imported hotstrings do the same.

## What is not imported

- `#{input:…}`, `#{combo:…}`, `#{upper:…}`, `#{lower:…}`, `#{envVar:…}`, `#{powershell:…}`, `#{shortcut:…}`.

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
