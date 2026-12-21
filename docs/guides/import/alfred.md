<!-- docs/guides/import/alfred.md -->

# Import from Alfred (macOS)

## Export

1. Open Alfred Preferences > Features > Snippets.
2. Right-click the collection in the list on the left and choose **Export…**.
3. Save the `.alfredsnippets` file. Repeat for each collection.

Or skip the export: drag the folder
`~/Library/Application Support/Alfred/Alfred.alfredpreferences/snippets`
(or one collection folder inside it) onto the import dialog. With Alfred's
preferences synced elsewhere, use the `snippets` folder of that
`Alfred.alfredpreferences`.

## What is imported

- Each collection becomes a category; its keyword prefix and suffix are added to every keyword.
- `{clipboard}`, `{clipboard:N}` (the history), the `.trim` `.uppercase` `.lowercase` `.capitals` modifiers, `{cursor}`, `{date}`, `{time}`, `{datetime}`, `{isodate}` with a style or a pattern and their arithmetic (`{date +1D}`), `{random:UUID}`, `{random:A,B,C}`.
- Alfred expands as soon as the keyword is typed and with its capitalisation: so does the imported hotstring. A snippet without auto-expansion is imported to fire after a space or punctuation.

## What is not imported

- `{snippet:…}` (a snippet inside another one).
- A snippet without a keyword (used from Alfred's viewer only).
- The `short`, `medium`, `long` and `full` date styles become Ergoptia's default date format: the preview flags them.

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
