<!-- docs/design/hotstring-import.md -->

# Hotstring import

The maintainer asked for migration scripts from the other text expanders on
Windows, macOS and Linux (2026-12-21). This page is the contract of the
shared importer; the per-tool export steps are in
[docs/guides/import/](../guides/import/README.md).

## One parser, three drivers and a command line

- `_shared/ui/hotstring_import/core.js` and one reader per tool under
  `adapters/` are classic scripts. The personal hotstrings editor loads them
  on the three drivers; `tools/lib/hotstrings/hotstring-import.cjs` loads the same
  scripts, in the order the page declares them, into a vm context for
  `npm run migrate` and the tests. No driver has a copy.
- The catalogue of tools (name, extensions, default folders per OS) is data:
  `_shared/hotstrings/data/import_sources.json`, projected onto
  `_shared/ui/_generated/hotstring_import_sources.js` by
  `tools/codegen/hotstrings/codegen-hotstring-import-sources.cjs`.
- YAML and ZIP come from pinned vendors (`js-yaml`, `fflate`) in
  `_shared/ui/vendor/`; property lists, CSV, HTML and RTF have small readers
  in the core.

## The model

A reader turns each snippet into an item: a trigger, an output built with the
output builder, the four flags of the personal file, a category path, the
look-alike codes and where it came from. What Ergoptia cannot reproduce is a
skipped record with a closed reason (`script`, `form`, `image`, `regex`,
`nested_snippet`, `no_trigger`, `empty_output`,
`template_refused`, `unsupported_variable`, `unsupported_kind`,
`action`); a line or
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
before it: `new`, `duplicate` (same trigger and output) or `conflict`. A new
row is imported (`add`, the default), imported turned off (`off`: written
`enabled = false`, kept in the file and never fired) or left out (`leave`). A
snippet turned off in its source arrives `off`. A conflict's resolution is `keep` (the default), `replace` (in the category the user had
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

The advice (`advice.js`) reads the plan before anything is written: duplicate
texts, triggers that fire at the wrong time, and triggers another entry has
already (`same_trigger`), judged by the editor's own rules
(`hotstring_trigger_conflicts.js`) over what would be on after the import; its
button turns the imported one of the two off.

## Ergoptia's own file

The editor's « Export… » buttons (`hotstring_editor/library_export.js`) write
a section or the ticked hotstrings as JSON, `format:
"personal-hotstrings/1"` then `sections` of `name`, `description` and
`entries`; an entry has `trigger`, `output` and only the options it uses
(`is_word`, `auto_expand`, `is_case_sensitive`, `final_result`, `template`,
`priority`, `enabled: false`). The host asks where to save it (page action
`export_file { name, content }`, answered by `window.exportResult({ ok, path,
reason })`). The `own_export` reader takes it back through the same preview; a
template is compiled again, and an entry that runs an action is refused both
ways, since the preview shows a text and a file must not bring an action
nobody saw.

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
`packages/features/tap-hold/catalog/common/defaults.toml` (the key catalogue, the hold picker's
modifiers and layers) and `_shared/shortcuts/data/actions/actions.toml` (the
tap actions). An item maps to a `[tap_hold.keys.<id>]` section or carries a
closed reason (`key_not_in_catalog`, `tap_not_an_action`,
`hold_not_available`, `layer_not_available`, `shortcut`, `combo`, `macro`,
`app_specific`, `mouse`, `unreadable`). Nothing is written: each driver's
writer owns `tap_hold.toml`, so the dialog and the command line give the
fragment to copy or to set from the Tap-Hold menu. A firmware keymap names a
key by what it taps, so a mod-tap maps only when it taps a catalogue key.

A script holding both hotstrings and remaps (AutoHotkey) gets both reports,
in the dialog and on the command line: the catalogue's `same_file_as` names
the other reader of the same file. Any other file goes to the kind that
recognizes it best.

## Tools found on the computer

A page cannot look at the disk, so each driver does and passes
`import_detected` (`[{ id, path }]`) in the init payload of the editor and of
the setup wizard. The dialog lists each tool with the path to choose; the
wizard only names them.

- The folders are the catalogue's `locations`, nothing else. A `*` ends a last
  segment only (the generator refuses it elsewhere); the path given is then the
  folder it matched in. A base that is unset or relative is skipped, with the
  XDG fallback where the catalogue names one.
- Existence only: one test per location, plus the names of a pattern's folder
  (at most `MAX_LISTED`). No file is opened before the user chooses it.
- It runs while a window opens, never on the typing path. A failure is logged
  and answers an empty list.
- The log holds a count, never a tool or a path.
- macOS and Linux share `_shared/hotstrings/engine/catalogue/import_detection.lua`,
  Windows has `hotstrings/engine/import_detection.ahk` and the command line
  `detectInstalled()`; all replay
  `_shared/tests/corpus/import_detection/cases.json`.

A tool that keeps nothing in a default folder (`locations` empty: it exports
on demand, or its folder is the user's choice) is not detected.

## The first-run wizard

The import offer is the last step of the setup wizard on every platform
(`_shared/ui/onboarding/import_step.js`). It starts at No, never refuses
Finish, and the finish payload always carries `import_now`; a host refuses a
payload without it.

Every driver restarts to apply the setup, so the answer has to outlive the
process: the host stores a one-shot request in its Storage port
(`_shared/onboarding/engine/import_request.lua`, `import_request.ahk`) once
the answers are saved, and the restarted driver takes it, deletes it, then
opens the editor on its import dialog as the tray row does. Deleted first, a
dialog that cannot open is reported once and never retried at every start.

## Tests of the dialog

`tools/test/test-onboarding-import-step.cjs` holds the offer in the three
hosts and the 21 locales;
`tools/test/browser/hotstring-import-dialog.playwright.cjs` uses the dialog
with the keyboard in Chromium and WebKit; the app window scans (WCAG 2.2 AAA,
400 % zoom, text spacing) open the wizard step, the dialog and its preview.
