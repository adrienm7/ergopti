<!-- docs/guides/import/phraseexpress.md -->

# Import from PhraseExpress (Windows, macOS)

## Export

PhraseExpress keeps its phrases in a `.pexdb` database (`.pxp` before
version 16) whose layout is not published, and it exports phrase files, not
tables. To import:

1. Open each folder in PhraseExpress and copy its autotext and phrase columns into a spreadsheet,
   with the header row `autotext,phrase,description,folder`.
2. Save it as CSV and drop it on the import dialog; set its format to « PhraseExpress ».

## What is imported

- The folder column becomes the category.
- `{#insertclipboard}`, `{#TAB}`, `{#ENTER}`, `{#ESC}` and the arrow keys.

## What is not imported

- `{#input …}` and forms, `{#autotext …}`, conditions and calculations.
- A `.pexdb` or `.pxp` file itself: the dialog shows a structure report for it.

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
