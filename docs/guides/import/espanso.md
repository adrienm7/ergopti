<!-- docs/guides/import/espanso.md -->

# Import from Espanso (Windows, macOS, Linux)

## Export

Nothing to export: drag Espanso's `match` folder onto the import dialog
(every `.yml` file in it and in its sub-folders is read):

- Windows: `%APPDATA%\espanso\match`
- macOS: `~/Library/Application Support/espanso/match`
- Linux: `~/.config/espanso/match`

`espanso path` prints the folder if you moved it.

## What is imported

- `trigger` and `triggers`, `replace`, `word: true`, `$|$` (the cursor), `html` and `markdown` bodies (as plain text).
- Variables: `date` (with its strftime format and its offset), `clipboard`, `echo`, `random`, global ones included.
- Espanso expands as soon as the trigger is typed, inside words too; `word: true` waits for a word boundary. The imported hotstrings behave the same.
- The file and its folders become the category (`base.yml` stays uncategorized).

## What is not imported

- `regex` triggers, `form` matches and `form`/`choice` variables, `shell` and `script` variables, nested matches, `image_path`.
- App filters (`filter_class`, `filter_exec`…) are not kept: the preview flags them.
- `propagate_case` is flagged: Ergoptia applies its own case rules.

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
