<!-- docs/guides/import/macos_text_replacements.md -->

# Import from macOS Text Replacements

## Export

1. Open System Settings > Keyboard > **Text Replacements…**.
2. Select the replacements (Cmd+A for all).
3. Drag the selection to the Desktop: macOS writes « Text Substitutions.plist ».
4. Drop that file on the import dialog.

## What is imported

- Every shortcut and phrase. They fire after a space or punctuation, as on macOS.

## What is not imported

- Nothing: replacements are plain text. A replacement without a shortcut is listed.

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
