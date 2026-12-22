<!-- docs/guides/import/autohotkey.md -->

# Import from AutoHotkey (Windows)

## Export

Drop your `.ahk` script on the import dialog: its hotstrings are read, and its remaps get a report of their own.

## What is imported

- `::btw::by the way` lines with their options: `*` (expand at once), `?` (inside words), `C` (case-sensitive), `R` and `T` (raw text), and `#Hotstring` defaults.
- Continuation sections between `(` and `)`, `Hotstring("::btw", "by the way")` calls.
- Send syntax: `{Enter}`, `{Tab}`, `{Left 3}`, `{U+00E9}`, `` `n ``, `` `t ``, and `^a`-style chords.

## What is not imported

- Hotstrings that run code (`X` option, or a body of code after `::btw::`).
- `O`, `B0`, `K`, `P`, `Z` have no Ergoptia equivalent: the preview flags them.
- Hotkeys and remaps (`^j::…`, `CapsLock::Esc`) are not hotstrings: the same
  file gets [a second report](autohotkey_remaps.md) for them.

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
