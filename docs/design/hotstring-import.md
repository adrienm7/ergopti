<!-- docs/design/hotstring-import.md -->

# Hotstring import

The maintainer asked for migration scripts from the other text expanders on
Windows, macOS and Linux (2026-12-21). This page is the contract of the
shared importer; the per-tool export steps are in
[docs/guides/import/](../guides/import/README.md).

## One parser, three drivers and a command line

- `_shared/ui/hotstring_import/core.js` and one reader per tool under
  `adapters/` are classic scripts. The personal hotstrings editor loads them
  on the three drivers; `tools/lib/hotstring-import.cjs` loads the same
  scripts, in the order the page declares them, into a vm context for
  `npm run migrate` and the tests. No driver has a copy.
- The catalogue of tools (name, extensions, default folders per OS) is data:
  `_shared/hotstrings/data/import_sources.json`, projected onto
  `_shared/ui/_generated/hotstring_import_sources.js` by
  `tools/codegen/codegen-hotstring-import-sources.cjs`.
- YAML and ZIP come from pinned vendors (`js-yaml`, `fflate`) in
  `_shared/ui/vendor/`; property lists, CSV, HTML and RTF have small readers
  in the core.

## The model

A reader turns each snippet into an item: a trigger, an output built with the
output builder, the four flags of the personal file, a category path, the
look-alike codes and where it came from. What Ergoptia cannot reproduce is a
skipped record with a closed reason (`script`, `form`, `image`, `regex`,
`nested_snippet`, `no_trigger`, `empty_output`, `disabled`,
`template_refused`, `unsupported_variable`, `unsupported_kind`); a line or
entry it cannot read is a warning (`unreadable_line`, `unreadable_entry`,
`stray_apostrophe`, `rich_text_flattened`, `encoding_replaced`) and the rest
of the file still imports.

The output builder writes a plain output (braces escaped as `{{}` and `{}}`,
keys as `{Enter}`) when nothing needs a variable, and a `template = true`
output otherwise (braces doubled, keys as `{key:…}`). Every template is
compiled by the shared template engine (`_shared/ui/hotstring_template.js`);
a refused one is skipped with the engine's reason. Dates of the strftime, ICU
and Moment.js dialects are translated to Ergoptia's tokens; a token with no
exact twin is approximated or dropped and flagged.

## Plan, apply, revert

`plan()` compares each item with the user's hotstrings and with the items
before it: `new`, `duplicate` (same trigger and output) or `conflict`, whose
resolution is `keep` (the default), `replace` (in the category the user had
it in) or `rename` (the first free `trigger2`, `trigger3`…). A folder becomes
a category; a category whose name folds (case, accents, spacing) to an
existing one's name or description reuses it.

`apply()` returns the new model and the ordered changes. The editor saves the
model through its own save path; the command line replays the changes as a
text edit of `personal_hotstrings.toml` that keeps every other line, verifies
the result parses and holds every row, then writes it with a
`<stem>.backup-<stamp>.toml` backup (skipped by the loaders) and an undo
journal. `revert()` takes an import back from the model as it is now and never
a row the user edited since; the command line's undo refuses when the file
changed after the import.

## Diagnostics

An unrecognized file is described by structure only: its kind, size, JSON key
paths and value types, XML element names, or line and column counts. No
trigger, text or value is ever part of it.

## Tests

`tools/test/test-hotstring-import.cjs` replays the corpus
`_shared/tests/corpus/hotstring_import/<format>/` (hand-made inputs, no
copyrighted content, an `expected.json` per format; `*.d` folders are zipped
at test time), and checks the plan, revert, the command line's file edit, the
diagnostics and the editor's script order.

## Remaps

`_shared/ui/remap_import/` reads the key remaps of Karabiner-Elements,
Kanata, KMonad, keyd, xremap, AutoHotkey (remaps and hotkeys), PowerToys
Keyboard Manager and the base layer of QMK and ZMK keymaps into one model
(key, tap, hold, kind) and judges each item against Ergoptia's tap-hold
rules, generated into `_shared/ui/_generated/remap_import_catalog.js` from
`_shared/tap_hold/data/defaults.toml` (the key catalogue, the hold picker's
modifiers and layers) and `_shared/shortcuts/data/actions/actions.toml` (the
tap actions). An item maps to a `[tap_hold.keys.<id>]` section or carries a
closed reason (`key_not_in_catalog`, `tap_not_an_action`,
`hold_not_available`, `layer_not_available`, `shortcut`, `combo`, `macro`,
`app_specific`, `mouse`, `unreadable`). Nothing is written: each driver's
writer owns `tap_hold.toml`, so the dialog and the command line give the
fragment to copy or to set from the Tap-Hold menu. A firmware keymap names a
key by what it taps, so a mod-tap maps only when it taps a catalogue key.

## Not done yet

- Auto-detection of installed tools runs in `npm run migrate -- --detect`;
  the dialog lists each tool's default folder for the user to drop, as a page
  cannot read the disk without the driver.
