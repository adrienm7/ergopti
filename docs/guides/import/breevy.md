<!-- docs/guides/import/breevy.md -->

# Import from Breevy (Windows)

## Export

Export or locate your Breevy library (a `.bvy` file) and drop it on the import dialog.

## What is imported

- Folders become categories; an abbreviation with several triggers (`a|b`) imports once per trigger.
- `%(clipboard)`, `%(cursor)`, `%(Key …)` with a repeat, the date parts `%(Day)`, `%(Month)`, `%(Year)`, `%(WeekdayName)`, `%(MonthName)`, `%(#Hour)`, `%(Minute)`, `%(Second)`.
- « Expand immediately » and « after a word-ending character » map to Ergoptia; Breevy's trigger key has no equivalent and is flagged.

## What is not imported

- `%(Input …)`, `%(Abbreviation …)`, program and web-page entries.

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
