<!-- docs/guides/import/own_export.md -->

# Import from Ergoptia (Windows, macOS, Linux)

## Export

In the personal hotstring editor, the « Export… » button of a category writes
that category to a file, and « Export… » in the selection bar writes the
hotstrings you ticked. The file is a readable JSON text: send it, or open it on
another computer.

## What is imported

- Every hotstring with its text or template, its options, its priority and its on or off state, in a category of the same name.

## What is not imported

- A hotstring that runs an action or a workflow: a file must not bring an action nobody saw. Create it again in the editor.
- A template this version refuses.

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
