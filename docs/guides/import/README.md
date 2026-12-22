<!-- docs/guides/import/README.md -->

# Importing from another app

Ergoptia imports the snippets of other text expanders into its personal
hotstrings, on Windows, macOS and Linux, from the hotstring editor or from the
command line. One parser does both (`_shared/ui/hotstring_import/`, contract in
[docs/design/hotstring-import.md](../../design/hotstring-import.md)).

## One page per tool

- [Ergoptia's own export (Windows, macOS, Linux)](own_export.md)
- [Alfred (macOS)](alfred.md)
- [Raycast (macOS, Windows)](raycast.md)
- [TextExpander (macOS, Windows)](textexpander.md)
- [aText (macOS, Windows)](atext.md)
- [Espanso (Windows, macOS, Linux)](espanso.md)
- [Text Blaze (browser, Windows, macOS)](textblaze.md)
- [Typinator (macOS, Windows)](typinator.md)
- [PhraseExpress (Windows, macOS)](phraseexpress.md)
- [Beeftext (Windows)](beeftext.md)
- [Rocket Typist (macOS)](rockettypist.md)
- [Breevy (Windows)](breevy.md)
- [Circut (macOS)](circut.md)
- [AutoHotkey (Windows)](autohotkey.md)
- [macOS Text Replacements](macos_text_replacements.md)
- [AutoCorrect lists (LibreOffice, Microsoft Office)](autocorrect.md)
- [AutoKey (Linux)](autokey.md)
- [Any spreadsheet (CSV / TSV)](csv.md)

## Key remaps

Remaps are not hotstrings: the dialog and the command line report, for each
remap of these files, what Ergoptia's tap-hold settings can reproduce and why
the rest cannot, with the `[tap_hold.keys.<key>]` settings to copy.

- [Karabiner-Elements (macOS)](karabiner.md)
- [Kanata](kanata.md)
- [KMonad](kmonad.md)
- [keyd (Linux)](keyd.md)
- [xremap (Linux)](xremap.md)
- [AutoHotkey remaps and hotkeys (Windows)](autohotkey_remaps.md)
- [PowerToys Keyboard Manager (Windows)](powertoys.md)
- [QMK keymaps](qmk.md)
- [ZMK keymaps](zmk.md)

## The import dialog

1. Tray menu > Hotstrings > Personal > **Importer depuis une autre
   application…**, or the « Importer… » button of the hotstring editor. The
   setup wizard ends on the same offer. The tools found on this computer come
   first, each with the folder or file to choose.
2. Drop files or whole folders (several at once), pick them, or paste an
   export's text. Each one is recognized; change its format when it is a plain
   CSV that came from a given tool.
3. The preview shows each source as a group: new triggers (import, import
   turned off or leave out), triggers you
   already have with the same text, and conflicts (with your hotstrings or
   within the import), each with « keep mine », « replace it » or « import
   under another trigger »; the category each goes to (an existing one of the
   same name is reused); the translations to check; what is not imported and
   why; the lines that could not be read.
4. Confirm. « Annuler l'import » takes the whole import back while the editor
   is open, leaving any hotstring you changed since as you made it.

An unrecognized file gets a structure report (key names, element names, row
and column counts, never a value) you can copy and send to ask for the format.

## The command line

From a checkout of the repository, with Node.js:

```sh
npm run migrate -- --detect                  # tools found in their default folders
npm run migrate -- ~/Downloads/Work.alfredsnippets   # preview, writes nothing
npm run migrate -- export.csv --format=textexpander --write
npm run migrate -- --undo                     # undo the last import
```

Options: `--on-conflict=keep|replace|rename`, `--category=<name>` (snippets
without a folder), `--target=<file>` (another `personal_hotstrings.toml`),
`--report=<file.json>`, `--formats`. A written import keeps a backup beside the
file (`personal_hotstrings.backup-<time>.toml`) and an undo journal;
`--undo` restores it only while the file is still the one the import wrote.
Quit Ergoptia's editor before writing from the command line.
