<!-- docs/guides/import/raycast.md -->

# Import from Raycast (macOS, Windows)

## Export

1. Open Raycast and run the **Export Snippets** command.
2. Save the `.json` file (it is not encrypted, unlike a full Raycast settings export).

## What is imported

- `{clipboard}` and `{clipboard offset=N}` (the history), `{cursor}`, `{selection}`, `{uuid}`, `{date}`, `{time}`, `{datetime}`, `{day}` with `format="…"` and `offset="…"`, and the `| uppercase`, `| lowercase`, `| trim` modifiers.
- Raycast expands as soon as the keyword is typed: so does the imported hotstring.

## What is not imported

- `{argument …}` (asks for a value) and `{snippet …}`.
- A snippet without a keyword (pasted from Raycast's list only).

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
