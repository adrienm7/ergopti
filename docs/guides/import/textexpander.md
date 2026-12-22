<!-- docs/guides/import/textexpander.md -->

# Import from TextExpander (macOS, Windows)

## Export

- **TextExpander 6 and later:** in the web app or the desktop app, open
  Import/Export > Export and download each group (you need the « Can Edit »
  permission on shared groups). The file is a `.textexpander` property list.
- **A group as CSV:** File > Export Group as CSV. In the import dialog,
  set the format of that file to « TextExpander » (a CSV says nothing of its origin).
- **Printable HTML:** a group printed to HTML imports too; formatted text is
  flattened and links keep their address in brackets.
- Older versions keep everything in
  `~/Library/Application Support/TextExpander/Settings.textexpander`.

## What is imported

- The group becomes the category.
- `%clipboard`, `%|` (the cursor), `%key:tab%` and the other keys, the date and time macros (`%d/%m/%Y`, `%A %e %B`, `%H:%M`…) with their `%@+7D` adjustment, `%%`.
- Case: « Case Sensitive » snippets match the case exactly; « Adapt to Case » is flagged in the preview (Ergoptia applies its own case rules).

## What is not imported

- Fill-ins (`%filltext:…%`, `%fillpopup:…%`…), `%snippet:…%`.
- AppleScript, shell and JavaScript snippets, and pictures.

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
