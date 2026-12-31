<!-- packages/layout/format/schema/layout-source-format.md -->

# Ergopti layout source, version 1

The layout source is a TOML 1.0 document identified by `format = "ergopti-layout"`
and `version = 1`. The executable schema is
`packages/layout/editor/src/common/layout_composer/source_model.js`; the existing
`smol-toml` codec owns parsing and writing. Comments and ordinary TOML strings,
inline tables and arrays of tables are accepted. A canonical save retains data,
not TOML comments or formatting.

A source is either **structured** (layers, dead keys and the other records
below, the form a user edits) or a **preserved import** (the original XML kept
byte for byte). The one generator,
`packages/layout/editor/src/common/layout_composer/source_compiler.js`, compiles a
structured source into a `.keylayout` per physical variant, lays out the macOS
bundle, and reports per record what each target leaves out. The Linux XKB and
Windows KLC exports compile the same records straight to their writers' canonical
form (`layout_composer/target_compiler.js`, see [Direct XKB and KLC
compilation](#direct-xkb-and-klc-compilation)), with no `.keylayout` in between. It is a pure classic
script: pages, the app webviews and the Node tools load it after
`composer_model.js` and `source_model.js` and pass it the key tables. The [unified
layout editor](layout-editor.md) consumes this model through
`layout_editor/source_io.js`; it adds no second format. The target remains
[KbdEdit parity](../../editor/docs/layout-generator-kbdedit-parity.md).

## Version and migration

The version is the integer `version` of the document. People keep and exchange
these files, so the format follows the rules of
[Change a data format](../../../../docs/howto/change-a-format.md): an added field
keeps version 1; a field removed, renamed or retyped, or a value whose meaning
changes, needs version 2 and a migration that every later reader still applies.
A reader refuses a version it does not know (`source_version`) and leaves the
file as it is.

## Commands available now

Run from the repository root with the pinned Node version and installed npm
dependencies. Output paths must not already exist.

```sh
npm run layout-source -- import-structured my_layout iso source.keylayout source.toml
npm run layout-source -- export-all source.toml build/layout-source/my_layout
npm run layout-source -- export-macos source.toml new-output-directory [bundle|iso|ansi]
npm run layout-source -- import my_layout iso source.keylayout source.toml
npm run layout-source -- validate source.toml
npm run layout-source -- report source.toml
npm run layout-source -- export-keylayout source.toml restored.keylayout
npm run layout-source -- export-xkb source.toml new-output-directory
npm run layout-source -- export-klc source.toml new-output-directory
```

`import-structured` converts a `.keylayout` into structured records (below);
`import` keeps it as a preserved import. Both take an explicit `iso` or `ansi`
keycode convention; the XML itself does not establish which physical convention
its author used. `export-all` writes `macos/`, `linux/` and `windows/` (each with
its `export.json`) and `report.json` into a new directory; a refused target
writes no folder and is listed with its reason. Generated Windows files go to a
build directory such as the ignored `build/layout-source/`, never into the
driver tree. `validate`
prints the accepted format/version/id. `report` prints every target's actual
tool support, artifact and refusal reason. `export-keylayout` is explicitly a
single-file preservation operation of an import; `export-macos` is the bundle exporter.
No command overwrites an existing destination, and an export refusal creates
no file. Input must be valid UTF-8.

`export-xkb` also requires Lua 5.4 on `PATH`. It creates a new directory containing
`<name>.xkb`, `<name>.XCompose`, `xkb_types.txt` and `export.json`, and prints the
same report. The reusable `exportXkb(document)` API in
`tools/lib/layouts/layout-source-xkb.cjs` returns a file map and report without filesystem
publication. It passes explicit input and assets to the shared Lua converter;
it does not invoke the regeneration script or depend on the working directory.
Compilation and admission finish before any output directory is created. A later
filesystem write failure is reported and may leave an incomplete directory.

The Linux result is explicitly **partial**, never a claim of native behavior
parity. Seven character levels are generated: base, Caps, Shift, Shift+Caps,
Command shortcuts, Option and Shift+Option, and four more when the source holds
a modifier on XKB's fifth level (see [Direct XKB and KLC
compilation](#direct-xkb-and-klc-compilation)). The report compares the actual
source entries (including action identities) against native selection for all
32 combinations of Shift, Caps, Option, Control and Command, listing changed
physical keycodes for each combination. Option becomes AltGr; Linux Alt,
Control and Super select the Command shortcut level. Source keycodes outside
the character-key table stay system-owned and are listed. Empty character
cells emit `NoSymbol` and are listed because inherited XKB behavior can differ
from disabling a source key. XCompose needs support from the consuming client;
macOS state cancellation and implicit fallback behavior are not certified.
Stateful actions without a physical binding are listed; only a single-scalar
action ID is admitted in that case, for its defined Unicode keysym fallback.

The conversion boundary refuses alternative hardware layouts, additional
modifier maps, sided modifiers, ranges/multipliers, unknown/duplicate XML
attributes, non-decimal/fractional numeric attributes, missing keymap/action
references, ambiguous transitions, controls on character keys or in action IDs,
states and outputs,
Compose conflicts and unplaced non-keypad typing keys. It reuses the canonical
reader's tag scanner; it is not an additional XML parser or a DTD validator.
An edited preserved import is refused; a structured source reaches the
converter as its canonical form, compiled straight from the source. Linux name/description
metadata are compiled, while other target preferences do not affect this
export. Description characters unsafe in the existing converter's XKB quoted
string are refused. Registry-specific driver hints are not inferred from a name.

The common registry corpus currently exports all four Ergopti variants with
document-specific partial reports; Bépo's alternative hardware maps and Ergo-L's
character-key control outputs are refused. Tests compare admitted files against
the existing converter byte for byte. Installation, native keyboard execution
and Windows DLL generation remain separate work. The pure browser
model stays conservative; the CLI's `report` augments it with the installed Lua
tooling route, including runtime failures.

`export-klc` requires the same Lua runtime and explicit Windows metadata:

```toml
[exports.windows]
locale = "fr-FR"
layout_id = "0000040c"
dll_name = "kbdlocal"
```

It creates `<dll_name>.klc` (UTF-16LE with BOM and CRLF) and `export.json` in a
new directory. `exportKlc(document)` in `tools/lib/layouts/layout-source-klc.cjs` returns
the bytes/report without writing. The existing Windows generator owns every
character row, Caps Lock flag, dead-key transition, ligature and native key name.
Its current limits are four UTF-16 units per ligature, one UTF-16 unit per dead
character/result, standard Caps Lock (no SGCAP/CAPLOKALTGR), and its existing
virtual-key allocation. Omissions are refused, including non-BMP or multi-unit
dead results, Caps-only keys the underlying model cannot emit, empty/unbound
stateful actions, cycles in keymap inheritance and Windows-reserved U+F000–U+F002 output.
Chained dead keys are accepted when every destination has an emitted dead key.

The name is one to eight lowercase letters/digits, starting with a letter.
`layout_id` must be a language LCID of the form `0000xxxx`; a custom `A0nnxxxx`
keyboard-layout ID cannot be reserved by KLC and is refused. Locale/LCID pairing
is retained as supplied, without claiming native Windows validation. The layout
name and optional author are written; quotes, backslashes and controls in quoted
metadata are refused. New artifacts explicitly start at version 1.0 because the
source schema has no release-version field; this is not the TOML schema version.

KLC reports **partial**: source Ctrl/Command combinations are not compiled, and
their actual source cells for all 24 affected modifier combinations are reported.
The report also retains each source mapping of system/keypad keys the character
table does not own. Windows supplies its normal control-key behavior; the KLC
generator emits the standard decimal point. Its assigned virtual keys are listed;
source shortcuts are not inferred from displayed characters. This does not certify shortcuts,
native loading or installation. No DLL, C sources or installer are published.

The common corpus exports Ergopti and Ergopti ANSI. Ergopti+ variants are refused
for their Caps Lock behavior; Bépo and Ergo-L keep the same structural/control
refusals as XKB. Tests compare character tables with the existing Windows golden
generator and exercise UTF-16 ligatures, chained dead keys, metadata and refusal
before output-directory creation.

## Imported documents and the lossless boundary

An import stores the complete XML in `imported_keylayout.text`, with its
physical convention in `imported_keylayout.convention`. That text is the sole
owner of imported mappings. The existing `LayoutComposer.parseModel` reader
checks that the file is readable; no second XML parser was introduced.

The conversion reader deliberately folds left/right modifiers and projects
the default hardware layout. It also does not model every action range or
attribute. Its result is therefore **not** serialized as a purported lossless
editable representation. Retaining the original text preserves comments,
declarations, alternative hardware layouts, modifier maps, inheritance,
state ranges and multipliers, terminators, non-BMP output, original line
endings and a byte-order mark. External/custom entity declarations are refused;
the standard external KeyboardLayout DTD declaration stays inert text and is
never fetched.

The tests prove `.keylayout` → TOML → `.keylayout` byte equality across all
registry entries, shared edge fixtures and a fixture covering those otherwise
unrepresented attributes. They do not certify that an arbitrary retained XML
document is a valid native macOS layout. Admission has the existing reader's
limits; native loading and a complete XML/DTD validator remain separate work.

Adding superset records, changing the layout name or physical convention,
requesting an ANSI relocation, or selecting a bundle/other variant makes the
preservation exporter refuse. It never returns old XML while ignoring those
edits. An imported source can still be saved with those records for a future
compiler. Native structural editing of the XML is not implemented by this model.

## Document schema

All records are closed: unknown fields are errors, including misspellings and
fields from a future schema version. The validator reports stable codes and a
source path, makes no changes, inserts no defaults and drops nothing. Duplicate
IDs, conflicting mapping kinds, duplicate selectors within a shortcut list,
unknown references and unpaired UTF-16 surrogates are errors. Unicode output
may contain non-BMP scalars, multiple characters, combining marks and controls.

Identifiers use `[a-z][a-z0-9_]*`. Physical key names use KeyboardEvent.code
spelling (`KeyA`, `IntlBackslash`, `NumpadEnter`, `AudioVolumeMute`), checked
syntactically as `[A-Z][A-Za-z0-9]*`. Action names, Windows flags and NLS
function names are also checked syntactically. A future compiler must admit
them against its actual catalogues and platform limits; structural validation
does not claim that every syntactically valid name is implemented.

| Record               | Required fields                                      | Optional fields and contract                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           |
| -------------------- | ---------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Root                 | `format`, `version`, `layout`, `physical`            | The records below. A new source without an import requires a layer named `base`.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |
| `layout`             | `id`, `name`                                         | `description`, `author`, unique `languages` strings; these describe the source, not installation state.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                |
| `physical`           | `base` (`iso` or `ansi`)                             | `keyboard`: `jis` or `abnt`, the hardware an `iso` source is for (see [JIS and ABNT keyboards](#jis-and-abnt-keyboards)); `ansi_extra_key`: where the ANSI derivation moves the ISO key left of Z (default `Backquote`); `ansi_swaps`: further `[key, key]` position pairs swapped for ANSI, each key in one pair at most. A structured source is always `iso`.                                                                                                                                                                                                                                                                                                                                                                                                                        |
| `imported_keylayout` | `text`, `convention` (`iso` or `ansi`)               | The exact original XML; no cached conversion projection.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               |
| `modifiers[]`        | `id`, `mode`, nonempty unique `keys[]`               | Mode is `held` or `locked`. Custom IDs, such as `roya` and `loya`, cannot shadow built-ins (`kana` is one, see [The Kana level](#the-kana-level)).                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     |
| `layers[]`           | `id`, `required[]`, `optional[]`, `keys`             | Ordered layers (the first matching selector wins); required and optional modifier IDs cannot overlap. `alternatives[]` holds further `{required, optional}` combinations selecting the same layer. `platform_keys` contains optional `windows`, `macos`, `linux` mapping tables, each overriding `keys` by physical position for that target. This retains the navigation editor's per-OS ownership. `ansi_keys` overrides `keys` in the ANSI variant only, after the derivation rule (an imported ANSI hardware map that the rule does not reproduce).                                                                                                                                                                                                                                |
| `dead_keys[]`        | `id`, `terminator`, `rules[]`                        | Optional `name`; `state` and `action_id`, the `.keylayout` state and dead-key action names when they differ from the defaults (the id; the terminator when it is one free character, else `dead_<state>`). A rule has exactly one of `input` (the typed text it answers to) or `input_dead_key` (a dead key pressed while this one is pending), unique within the dead key, and at least one of `text` or `next`; `next` names a declared dead key. Cycles and multi-character results are representable.                                                                                                                                                                                                                                                                              |
| `magic[]`            | `id`, `rules[]`                                      | A layout's own magic key's table ([magic and repeat keys](../docs/magic-and-repeat-keys.md)): each rule has `after` (one or two characters of output text, unique within the table) and `types` (a text of one to `types_max` characters, 256: `context_keys` of `analysis_model.json`, the one value the validator, the importers and the three emulation engines read); optional `fallback`, a text of that length or empty, typed when no rule's `after` ends the text typed. The longest matching `after` wins. A table is independent of the keys: a table no `magic` mapping names is valid (it travels to the drivers only once a key names it). A longer context is refused (`source_magic_context`), a text outside one to `types_max` characters too (`source_magic_types`). |
| `keys.<physical>`    | None                                                 | `name`, `caps_lock` (`unaffected`, `shift`, `separate`), `caps_altgr` boolean, `virtual_key` integer 0–255, `shortcut_key` (a physical key other than this one, see [A key's shortcut key](#a-keys-shortcut-key)). `separate` requires `caps_layer` and `caps_shift_layer` referencing layers; those fields are forbidden in the other modes.                                                                                                                                                                                                                                                                                                                                                                                                                                          |
| `remap`              | None                                                 | Physical source keys map to physical target keys; an empty target disables the key. Repeated destinations are legal.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   |
| `shortcuts[]`        | `key`, `modifiers[]`, `send_key`, `send_modifiers[]` | Physical chord output is independent of typed text. Modifiers reference built-ins or declarations; duplicate unordered source chords are refused.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      |
| `tap_holds[]`        | `key`, `tap`, `threshold_ms`                         | Exactly one of `hold_layer` or `hold_modifier`, referencing its declaration. Threshold is a positive safe integer in milliseconds. `tap` is a mapping.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `windows`            | None                                                 | Unique `flags[]` identifiers (`altgr`, `shiftlock`, `lrm_rlm`), `nls[]` records, `key_names` (`sc_<hex>` or `e0_<hex>` → name, for scan codes no registry key names) and `kana_key` (the physical key holding Kana, Right Alt by default). Each NLS record has `key`, `modifiers[]`, `function`, with optional `parameter_key`, `keyup_function`, `keyup_parameter_key`; source chords are unique.                                                                                                                                                                                                                                                                                                                                                                                     |
| `exports.macos`      | `format`                                             | `bundle` (ISO + ANSI, the default), `iso` or `ansi` (one `.keylayout`). `icon`/`ansi_icon`: a PNG file name beside the source (see [macOS bundle](#macos-bundle)). `internal_name`/`ansi_internal_name` (file name, `KLInfo_` key and strings key; default the layout id and `<internal>_ansi`), `ansi_display_name` (default `<name> ANSI`), `keyboard_id`/`ansi_keyboard_id` (default derived from the internal name), `input_source_id` (default `com.apple.keyboardlayout.<id>`, ANSI adds `.ansi`), `version` (default `1.0`). The preservation command refuses any format other than the import's convention.                                                                                                                                                                    |
| `exports.windows`    | None                                                 | `locale`, `layout_id`, `dll_name`, `copyright`, `company` strings, `descriptions` and `language_names` (LCID in 4 lowercase hex digits → text, the DLL's version texts). KLC requires the first three; `layout_id` must be a language LCID, while custom KLIDs remain reserved for a future installer.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 |
| `exports.linux`      | None                                                 | `name`, `description` strings. XKB export requires an identifier name and a description without quotes, backslashes or controls.                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       |

A key mapping has exactly one of `text`, `dead_key`, `action`, `key`,
`repeat`, `magic` or `disabled = true`. `repeat = 1` types the last character
typed again, `repeat = 2` the one before it (the skip-repeat key); `magic`
names a `magic[]` table. Both read the output text typed before them, never the
keys pressed: no native layout file holds them, so every export lists them
(`context_key_not_in_<format>`) and the drivers' emulation types them, on native
layers too, from the text each driver last typed (a tap-hold's tap cannot be
one: `context_key_tap_not_emulated`). The emulation table carries the named
tables under `magic` and the bound `magic_types_max`; `context_source.toml`, its
golden `context_emulation.json` and `context_vectors.json` pin them. A `magic`
mapping may carry a `text` too (`magic = "id"`, `text = "★"`): the key then types
that text where no rule of its table applies, and the rule's text where one does
(the table's `fallback` is not used by such a key). That is how Ergopti+'s ★ key
is both a hotstring trigger and a magic key: the layout's rule is decided first
(the emulation sits below the hotstring engine), so a press that a rule answers
types the rule's text and no ★ reaches the hotstring engine, and a press that no
rule answers types ★ as usual, which the hotstring engine then reads as its
trigger; what a rule types is typed text like any other, so hotstrings read it
from the buffer. A key is chosen by its position (the key panel's « Magic key of
the layout »), and its own character by the panel's « Own character » field.
A `repeat` mapping carries a `text` the same way (`repeat = 1`, `text = "·"`):
the key repeats the character typed `repeat` places back, and types its own text
where there is nothing to repeat (less than that much text typed since the
context started); the key panel's « Own character, typed when there is nothing to
repeat » sets it. The text is typed by the key alone, so a character a repeat key
types after a letter is the letter, never its text. The `key` form may also contain a unique `modifiers` array.
A `text` mapping takes part in the dead keys through its **compose identity**:
the text itself, or `compose_as` when the key answers to another rule input (the
Ergopti+ magic key types `★` and composes as `j`). `compose = false` types the
text outside every dead key: a pending dead key types its terminator, then the
text.
Empty text is an explicit empty output. Dead keys and modifiers must resolve
to declarations. A layout with levels beyond Shift and AltGr (the Neo family's
Mod3 and Mod4) is written with these records alone: each modifier a held
custom modifier on its keys (Caps Lock and the ISO key left of Enter, the key
right of left Shift and AltGr), each level a layer it requires
(`packages/analysis/analyzer/docs/layout-analysis.md`, « Layout file formats »). The macOS `.keylayout`
leaves them out, XKB takes one on its fifth level and the drivers' emulation
holds them on all four keys, Caps Lock and AltGr included (macOS: all but Caps
Lock), each target listing the rest by path. The built-in modifiers are `shift`, `control`, `alt`, `meta`,
their `_left` and `_right` variants, and `caps_lock`, `num_lock`, `scroll_lock`.
Their separate names avoid collapsing platform-specific shortcut semantics.

For example, this new source expresses a ligature, a locked custom modifier,
a navigation layer, a physical shortcut and a tap-hold. It validates, saves and
compiles; every export lists the custom modifier, its layer (with the action
mapping it holds), the shortcut and the tap-hold as omitted. The fuller fixture
`common/tests/corpus/layouts/source/source.toml` and its golden
`source.keylayout` pin the compiler.

```toml
format = "ergopti-layout"
version = 1

[layout]
id = "my_layout"
name = "My layout"

[physical]
base = "iso"
ansi_extra_key = "Backquote"

[[modifiers]]
id = "navlock"
mode = "locked"
keys = ["ScrollLock"]

[[layers]]
id = "base"
required = []
optional = []
keys = { KeyA = { text = "a" }, KeyB = { text = "ffi🦆" } }

[[layers]]
id = "nav"
required = ["navlock"]
optional = []
keys = { KeyJ = { action = "arrow_left" } }

[[shortcuts]]
key = "KeyA"
modifiers = ["control"]
send_key = "KeyB"
send_modifiers = ["control"]

[[tap_holds]]
key = "CapsLock"
tap = { key = "Escape" }
hold_layer = "nav"
threshold_ms = 180

[exports.macos]
format = "bundle"
```

## The generator

### Structured import

`importStructured` reads a `.keylayout` with the composer reader and refuses
what its records cannot hold: a nonzero `defaultIndex`, an action without a
neutral transition, or two dead-key actions entering one state. Several hardware
layouts are imported as Bépo declares them: one modifierMap, keyboard type 0
alone on the ISO map the layers come from, every other type on one ANSI map
(ISO convention only). Each layer's `ansi_keys` then holds the ANSI map's keys
where it differs from the derivation rule, so the bundle's ANSI variant types
what the ANSI map types; the per-hardware automatic choice becomes the bundle's
two variants. Any other combination is refused (`source_import_hardware_layouts`),
as is an ANSI key typing nothing where the rule types something. A printable key
at a macOS code no key table names (Ergo-L's code 66, a legacy keypad position)
is named `MacCode<n>`: the macOS target places it, XKB and KLC list it as
`mac_only_key_code_not_in_<platform>`. An action with an empty id that no key
reaches (Bépo declares one) has no behavior and is not imported. Each `keyMapSelect` becomes a layer named after its first
selector's required modifiers, its unfolded tokens kept (`shift` is the left
Shift, `anyShift` either). Action and state names survive where the compiler
would not derive them. System keys typing their standard control output are left
implicit; every other key is recorded. Physical names come from
`mac_keycodes.json` (the 49 character keys, by convention), `physical_keys.json`
and the keys no layer binds in `hid_usages.json` (`unregistered`; F13 wins over
PrintScreen for the same macOS code).

The tests import the registry `ergopti`, `ergopti_ansi`, `ergopti_plus`,
`ergopti_plus_ansi`, `bepo` (ISO and ANSI maps) and `ergol` (an ANSI-numbered
file, compared with the ANSI variant) files, write and reread the TOML, compile it and compare the
result with the original as macOS runs it: the same selectors, and the same text
for every key of every keyMap from every reachable pair of dead-key states. The
XKB files of the structured sources equal those of the original files byte for
byte, and the Ergopti KLC likewise.

### Compilation and what is left out

`compileKeylayout(source, tables, {variant, platform})` writes one keyMap per
layer whose modifiers have a `.keylayout` token, the standard control output of
every system key a layer does not map, one action per compose identity that a
rule answers to (keys typing a text no rule uses stay plain outputs), one action
per dead key, and its terminators. A remap between two character keys is applied
natively (the source key does what the target did, read before any remap). The
report lists, with a stable reason, every record no `.keylayout` holds: custom
modifiers and their layers, remaps of system or modifier keys, shortcuts,
tap-holds, Windows flags, per-key Caps Lock fields (layer selection owns Caps
Lock there), `action`/`key` mappings, and keys with no macOS code. Two keys
sharing a compose identity with different texts are refused
(`source_compose_conflict`).

The ErgoptiPlus composer host still records this `.keylayout`; the Linux XKB and
Windows KLC exports, and the Linux install, compile the source directly (next
section).

### Direct XKB and KLC compilation

`LayoutTargetCompiler.target(source, tables, platform)` compiles a structured
source to the canonical form both writers read (schema 1 of
`packages/layout/layouts/src/common/engine/composer/keylayout.lua`), through the same keyMaps,
actions and transitions as the `.keylayout` (`compileModel`), and a preserved
import stays its own XML. Each target chooses which source modifier reaches
which of its levels:

| Source modifier                                                            | Linux XKB                                                                                   | Windows KLC                                                                                                                           |
| -------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `shift`, `caps_lock`, `meta`, `control`                                    | Shift, Lock, the Command shortcut level                                                     | Shift column, Caps Lock attribute; Ctrl/Command are not compiled                                                                      |
| `alt`, `alt_right`                                                         | AltGr (level 3, `ISO_Level3_Shift` on Right Alt)                                            | AltGr columns (Ctrl+Alt)                                                                                                              |
| `kana`                                                                     | AltGr, unless Alt selects a layer: then the fifth level when its key can hold it            | The Kana bit (shift state 8) when `windows.kana_key` has a plain scan code, else AltGr                                                |
| A custom modifier, a sided one (Right Ctrl, Left Alt, either Shift or Win) | The fifth level (`ISO_Level5_Shift`, or `ISO_Level5_Lock` when locked) on its modifier keys | The Roya, then Loya, then a free Kana bit (16, 32, 8) on its key's plain scan code; a custom `roya` or `loya` takes its own bit first |

XKB has one fifth level: the first such modifier in layer order whose keys
can hold it (Caps Lock, either Shift, Control, Win, Left Alt or Menu: a
character key keeps its row, Right Alt stays AltGr) takes it; the type grows to
eleven levels (`ERGOPTI_ELEVEN_LEVEL`, written from the shipped seven-level type
into the exported `xkb_types.txt`) and its keys get a one-keysym row (XKB gives it `ONE_LEVEL`) after the
template's level-three include. A KLC row puts the bit's virtual key on its key
(`VK_KANA`, `VK_OEM_FJ_ROYA`, `VK_OEM_FJ_LOYA`); an E0 key (Right Ctrl, Right
Alt, the Win keys) cannot move there, and Roya and Loya cannot lock. The key
holding a level no longer acts as its own modifier, which the reports say.
Decided by the agent on 2026-11-13, to review by the maintainer.

The rest is left out with a stable reason (`xkb_level5_taken`,
`modifier_key_cannot_hold_xkb_level5`, `modifier_key_not_in_klc`,
`modifier_key_taken_in_klc` (another modifier's bit is on that key, whose scan code
a KLC names once),
`locked_modifier_not_in_klc`, `klc_modifier_bits_taken`, `kana_level_taken_by_alt`,
and the `.keylayout`'s own reasons spelled for the format, such as
`shortcut_output_not_in_xkb`), and the driver's emulation table performs it. A
disabled character key becomes an empty cell (`disabled_key_is_empty_cell`).
With none of these extra levels the canonical form is exactly the reading of the
compiled `.keylayout`, so the shipped layouts keep their bytes
(`tools/test/test-layout-source-compiler.cjs`, which also pins
`common/tests/corpus/layouts/source/direct_levels.toml`; the page writes the
same files, `tools/test/test-layout-editor-target-exports.cjs`). Each writer's
own report (projection levels, KLC column limits, `level5`, `modifier_bits`)
follows.

The Linux install takes the same compilation: the page's install payload carries
`target` (`LayoutTargetCompiler.hostTarget`: `format = "ergopti-layout-target"`,
`version = 1`, the layout id, `platform = "linux"`, the canonical form and the
fifth level's keys), which `composer.lua` `check_target` admits (this source's,
this driver's, references resolved, named as the `.keylayout`, a writable fifth
level, at most `max_target_bytes`) and stores as `target_file`. The Linux
registry then writes the installed XKB from it, at install and for every later
number-row conversion; a save without one drops it, so a `.keylayout` is never
converted beside an older target. It is the plain reader's reading (an empty
transition passes, as the host read it before), not the exports' strict one.

### The Kana level

`kana` is a built-in modifier: Windows' Kana level (`KBDKANA`), which Ergopti's KbdEdit layout uses in place of
AltGr. Each target maps it to its closest native level; decided by the coordinator on 2026-11-11, to review by the
maintainer:

| Target                | Kana becomes                                                                                                           | Cannot                                                                                                                        |
| --------------------- | ---------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| macOS `.keylayout`    | The Option level (`anyOption`), where Ergopti's macOS layout puts it; KbdEdit's own export uses Command.               | Keep Option shortcuts free: both Option keys select the level, as for any macOS layout with Option text.                      |
| Linux XKB             | The AltGr level (`ISO_Level3_Shift`); the fifth level when Alt takes AltGr and Kana's key can hold it.                 | Have a separate Kana level beside AltGr on Right Alt.                                                                         |
| Windows KLC           | The Kana bit (shift states 8 and 9) when `windows.kana_key` has a plain scan code, else the AltGr columns.             | Move Kana to Right Alt (an E0 key): the keyboard DLL generator (`packages/layout/generator/docs/layout-windows-dll.md`) does. |
| Emulation and preview | A native layer: no driver reports Kana, so the engines know the id and never select it; the preview types it with Alt. | Emulate a Kana level the target left out.                                                                                     |

No collision with Ergopti's own Option on macOS: Ergopti's macOS layout (`packages/layout/layouts/catalog/common/ergopti/ergopti.keylayout`)
already types this level with Option (keyMaps `anyOption caps?` and `anyOption anyShift caps?`), and ErgoptiPlus's
Karabiner rules make the right Command key a right Option, the AltGr the maintainer types this level with; the
Kana level of `ergopti.toml` on Option equals that layout's Option level on every character key, with and without
Shift (`test-layout-sources.cjs`). KbdEdit's export numbers the two keys Apple numbers apart the ANSI way (code 50
left of 1), so `ergopti.toml` was imported with that convention: `ê` on the ISO key, `$` left of 1, as the
registry layout and the older Kalamine KLCs have them. The script-control chords that hold a right-hand AltGr
read the same physical key. On Windows the level is the real Kana (KBDKANA on Right Alt through `VK_OEM_8`, see
[layout-windows-dll.md](../../generator/docs/layout-windows-dll.md)), so Right Alt never doubles as AltGr there.

When the source also selects a layer with `alt`, `alt_left` or `alt_right`, Kana cannot share the Option level: its
layers are left out with `kana_level_taken_by_alt` (macOS, Linux, Windows KLC, emulation). Without such a layer, a
layer asking for `kana` and a custom modifier together is left out with `modifier_not_in_keylayout`, by the
`.keylayout` and the emulation alike: no driver reports Kana beside a modifier it emulates. `packages/layout/layouts/catalog/common/ergopti/sources/ergopti.toml`,
imported from KbdEdit's macOS export of Ergopti v2.2.2 (Command renamed back to `kana`), compiles to that export with
Kana on Option, every key, level and dead-key state (`tools/test/test-layout-sources.cjs`).

### ISO edits, ANSI derived

Decided 2026-11-06: the user edits the ISO layout. The ANSI variant swaps the
mapping of `IntlBackslash` with `ansi_extra_key` (default `Backquote`), then each
`ansi_swaps` pair. The Ergopti rule
(`keylayout_ansi_creation.py`: macOS codes 10↔50 and 42↔30) is
`ansi_swaps = [["Backslash", "BracketRight"]]`; with it the compiled ANSI
variants of Ergopti and Ergopti+ behave exactly as the registry ANSI files.

### JIS and ABNT keyboards

A JIS (Japanese 106/109-key) or ABNT (Brazilian ABNT 2) keyboard is an ISO board with
keys of its own, which `physical_keys.json` registers by their W3C codes: `IntlYen`
(right of Equal), `IntlRo` (right of Slash, ABNT C1), `NonConvert`, `Convert` and
`KanaMode` (around the JIS space bar) and `NumpadComma` (ABNT C2, the Brazilian keypad
point). Their boards are `keyboard_forms.json`, which no driver parses: the registry
every driver loads at boot grew by six records (a few percent of its AutoHotkey parse
time, measured on 2026-11-17) instead of a JIS and an ABNT entry per key (about 40 %).
`physical.keyboard` names the hardware; the editor draws that board by default.

| Key                                 | macOS `.keylayout` | Linux XKB | Windows KLC    | Windows DLL (`kbd-dll`)       |
| ----------------------------------- | ------------------ | --------- | -------------- | ----------------------------- |
| `IntlYen`                           | code 93            | `<AE13>`  | 7D `OEM_AX`    | 7D `VK_OEM_AX`                |
| `IntlRo`                            | code 94            | `<AB11>`  | 73 `ABNT_C1`   | 73 `VK_ABNT_C1`               |
| `NumpadComma`                       | code 95            | `<KPPT>`  | 7E (`ABNT_C2`) | 7E `VK_ABNT_C2`               |
| `NonConvert`, `Convert`, `KanaMode` | none               | none      | none           | 7B, 79, 70 (`VK_NONCONVERT`…) |

- The macOS codes are HIToolbox's `kVK_JIS_Yen`, `kVK_JIS_Underscore` and
  `kVK_JIS_KeypadComma`; macOS reports no keycode for Henkan, Muhenkan and
  Katakana/Hiragana (IOHIDFamily's `Cosmo_USB2ADB.c` maps their HID usages to none), so
  the `.keylayout` compiler and the XKB and KLC exports, which compile through the same
  macOS-coded canonical form, list a character on them as `physical_key_not_in_<format>`.
  The Mac JIS Eisu and Kana keys (codes 102 and 104) stay `Lang2` and `Lang1`.
- XKB names come from xkeyboard-config's `keycodes/evdev` (`<KPPT>` is its alias of
  `<I129>`, `KEY_KPCOMMA`). `mac_keycodes.json` lists the three keys apart
  (`extra_keys`), and the XKB converter writes such a key, after the template's level3
  include, only when the layout types on it; the KLC generator writes no row for a key no
  column types on. A layout without them keeps its bytes.
- Virtual keys: kbd.h's type-4 table gives 0x73 and 0x7E `VK_ABNT_C1` and `VK_ABNT_C2`
  (Microsoft's KBDBR.DLL keeps them). Yen has none there; KBD106.DLL's `VK_OEM_5` is the
  type-4 table's Backslash, so Yen takes `VK_OEM_AX` (KLC and DLL alike). A character on
  the key wins over this default by the generator's usual rules (a « . » takes
  `OEM_PERIOD` in a KLC).
- A `jis` source's DLL states the keyboard type 7 (KEYBOARD_TYPE_JAPAN) with the 106-key
  sub-type 2, as KBD106.DLL does, and sends the input-method keys' virtual keys
  (`VK_DBE_HIRAGANA`, `VK_CONVERT`, `VK_NONCONVERT`) even where it types nothing on
  them; an `abnt` one is a type-4 DLL ([layout-windows-dll.md](../../generator/docs/layout-windows-dll.md)).
  A DLL read back gives `keyboard = "jis"` again, never `abnt` (Windows has no ABNT type).
- Importers: the structured `.keylayout` import names codes 93 to 95 by the registry,
  the KLC reader (`kbd-dll` and the Comparer's) by scan code, the Comparer's XKB reader
  by `<AE13>`, `<AB11>`, `<KPPT>` and `<I129>`. Keyboard Layout Analyzer has no JIS
  or ABNT board, so a KLA file carries none of these keys.
- On Windows the emulated layers of the source emulation take Yen and Ro like every
  character key and leave the input-method keys to the IME, as they leave the menu key.
- `tools/test/test-layout-jis-abnt.cjs` proves the boards, the analysis keyboards and
  the round trips of `common/tests/corpus/layouts/source/jis.toml` and `abnt.toml`
  through every format, and reads Microsoft's KBDJPN, KBD106 and KBDBR where present.

### macOS bundle

`exportMacos` writes, by default, `<internal>.bundle/Contents/` with
`Info.plist` (one `KLInfo_<internal>` entry per variant, its `TISInputSourceID`
and the first `layout.languages` entry as `TISIntendedLanguage`),
`version.plist`, `Resources/<internal>.keylayout` and
`<internal>_ansi.keylayout`, and `en.lproj`/`fr.lproj` `InfoPlist.strings` in
UTF-16LE with a byte-order mark, keyed by the internal name, as the shipped
Ergopti bundles are: macOS rejects a bundle whose strings are keyed by the input
source id. `iso` and `ansi` write one `.keylayout`. Native loading by macOS is
not certified by the export.

Icons: `exports.macos.icon` names a square PNG (16, 32, 64, 128, 256, 512 or
1024 pixels) beside the source file, `ansi_icon` the ANSI variant's own (else
the same). Each variant gets `Resources/<internal>.icns`, holding the PNG as
the element of its size, and its `KLInfo_` entry names it (`ICNS`,
`TISIconIsTemplate` false), as the shipped Ergopti bundles do; a single
`.keylayout` gets `<internal>.icns` beside it. The CLI passes the PNG
bytes in; the compiler reads only the PNG header and refuses a missing file,
another format or an unsupported size (`source_icon_missing`, `source_icon_png`,
`source_icon_size`). The editor page holds the source alone, so it exports without the icons it names and
reports each as omitted (`source_icon_missing`); the CLI refuses a file it cannot read. Without an icon macOS shows its generic layout icon and the
report says so. The image is the user's: the generator draws none.

### Emulation of what no `.keylayout` holds

`compileEmulation(source, tables, {platform})` writes the **emulation table**
(`format = "ergopti-layout-emulation"`, `version = 1`, JSON) of the records the
platform's compiled `.keylayout` leaves out: every custom modifier with the keys
a driver sees (held or locked), every layer in order with its selectors, whether
the `.keylayout` holds it (`native`) and the mappings the emulation performs
(all of an emulated layer's `text`, `key`, `dead_key` and `disabled` mappings;
a native layer's `key` chords), the shortcuts, the tap-holds and the remaps of
system keys. A held custom modifier stays on while any of its keys, or a
tap-hold that holds it, is down, as with the two Shift keys, and two tap-holds held together each keep their
own hold until their own release; the layer of the last one started wins. A custom modifier may be held on Caps Lock and AltGr (`CapsLock`,
`AltRight`): each driver's hook then takes the key as a plain key, so Caps Lock
does not toggle and AltGr selects no system level (Windows suppresses SC03A
and SC138 and ignores the LCtrl an AltGr layout adds; Linux keeps the grabbed
evdev key from XKB, `onHeldModifierKey`; macOS deletes right Option's
flagsChanged edges and clears the Option flag from the keys under it). On
macOS an event tap sees only Caps Lock's lock flag change on a press, never the
release, so the table lists the key under `requires` with the integration that
holds it (`{ path, requirement = "karabiner_integration" }`,
`platform_reason.caps_lock_level_needs_karabiner_on_macos`): while the
Karabiner integration is on, the generator deploys a managed rule turning Caps
Lock into keypad =, pressed and released with it, which the emulation takes as
Caps Lock and deletes (no lock toggle, no light). CapsWord's Caps Lock triggers
(AltGr or the layer with Caps Lock, Caps Lock ending an active CapsWord) and a
tap or hold the user assigned to Caps Lock come first, as the Linux tap-hold
remapper runs before the emulation; the rule follows the layout and the
integration at every regeneration and skips the listed games. Without the
integration Caps Lock stays macOS's lock. A table without such a key carries
no `requires`. When an emulated layer or
a tap types a dead key, the table adds `dead_keys` (every dead key it reaches
and its rules, `inputs` by typed text and `dead_inputs` by dead key),
`compose_keys` on each native layer (what its keys answer a rule with: their
text or the `.keylayout`'s dead key) and `compose` on a text mapping whose
compose identity differs from its text (empty for `compose = false`); a table
without one is written exactly as before (`ergopti_emulation.json` pins the
Ergopti layouts). `not_emulated` lists, with a stable reason, what even the
emulation cannot perform: actions in an emulated layer, layers or chords
needing a sided modifier other than `alt_right` (no driver reports sides), keys
the physical-key registry does not have (`ScrollLock`, `F13`, `Pause`) and the
other modifier keys (Shift, Control, left Alt, the Meta keys).

One engine performs it: `packages/layout/layouts/src/common/engine/composer/source_emulation.lua` on macOS
and Linux, its twin `packages/layout/editor/src/common/layout_composer/source_emulation.js` for the
web. A press goes first to it, then (when it leaves the key alone) to the
keylayout emulation or the OS. Selection is TN2056's: the first layer whose
selector matches the held built-in modifiers and the active custom ones; an
unsided id (`alt`) matches either side, two sides never match; an emulated layer
types nothing on a key it does not map. A shortcut matches its exact modifiers,
Caps Lock ignored unless named, and sends its key with its own modifiers; a
remap sends its target with the held modifiers, an empty target disables the
key. A tap-hold follows the shared tap-hold catalogue's typing rule (as macOS
resolves it): a press under the pending key before its threshold types the tap
first, a press after it or the threshold passing (`tick`) starts the hold of the
layer or modifier (a built-in one the driver applies to the keys under it), and a
release before the threshold types the tap. A hold reaching a native layer sends
each key it does not map with the held modifiers and those its first selector
requires, since no modifier the user holds selects that layer on the OS. A dead
key composes as TN2056 does: the next key's text (or the dead key it types)
answers a rule, which types its text or leads to its next dead key; any other
key ends it with its terminator, then types as it would. Modifier presses leave
it pending, its own auto-repeat and release type nothing, and while AltGr holds
a custom modifier the `alt_right` a driver reports is no level. No keystroke is held back or
reordered (decided by the coordinator on 2026-11-11 overnight, to review by the
maintainer: the release-order rule of Windows and Linux would need the drivers
to delay and replay keys).

`export-emulation <source.toml> <output.json>` writes the three platforms'
tables (the committed goldens are regenerated by
`tools/codegen/layouts/codegen-layout-source-emulation.cjs`); `export-all` adds `emulation/` (one table per platform and its report)
and `web/` (the macOS `.keylayout` and its table: the web emulation types both,
having no installed layout). The fixture
`common/tests/corpus/layouts/source/emulation_source.toml`, its golden
`emulation.json` and the typing vectors `emulation_vectors.json` pin the
compiler and the engines (`npm run test:layout-source-emulation`, the Lua
contract `common/tests/lua/source_emulation_contract.lua` on both drivers and
`windows/tests/unit/layouts/engine/registry/test_source_emulation.ahk`); Neo 2
from the layout library (`neo2_source.toml`, its tables `neo2_emulation.json`
and `neo2_vectors.json`, a case naming the platforms it holds on) pins Mod3 and
Mod4 on Caps Lock and AltGr, ¡ ¿ and the Mod4 dead ¨ on the same engines.

### Drivers: the source through the layout composer host

On macOS and Linux the layout manager page may save an Ergopti source in place
of a composition: it sends the TOML and the `.keylayout` the shared compiler
built from it (`composer_save` with `source` instead of `declaration`), and,
when the source has records no `.keylayout` holds, the emulation table the
compiler wrote for that driver's platform (`emulation`, JSON text).
`packages/layout/layouts/src/common/engine/composer/composer.lua` checks the bounds (`source_file`,
`max_source_bytes`, `emulation_file`, `max_emulation_bytes` in
`packages/layout/layouts/src/common/data/defaults.json`), the format and version, the display
name, and that the layout carries the source's internal name (a preserved
import must send its own XML); a table must compile in the shared engine and be
this source's (`layout`) for this driver (`platform`). It stores the TOML and
the table, removes the other form (and a table a later save no longer sends),
and installs the layout as the `composed` entry, which each driver then
emulates or installs as for any composition. The host never recompiles: what
it stores is what the page compiled.

While the composed layout is emulated, the driver's layout emulation
(`packages/layout/layouts/src/macos/engine/registry/emulation.lua`,
`packages/layout/layouts/src/linux/engine/registry/emulation.lua`) also loads the stored table and
hands each press to the source emulation first. On Linux the keyboard hook's
consumption receipt names a `release_callback`, called once on the consumed
press's key-up: a held custom modifier or a tap-hold key ends there; a real
press of a key the engine still holds means a release was lost and is settled
first. Texts are typed in the key's place, keys go out through the input
broker with exactly their modifiers. On macOS one output rides the key-down
event itself (its text, or its key code and flags, the key-up rewritten
alike) and several are posted after the callback in physical order; the keyUp
tap ends the held keys. A built-in modifier a tap-hold holds is added to the
keys pressed under it (typed shifted, or sent with it), not to a mouse click.
The report's `driver_macos` and `driver_linux` list what neither the
`.keylayout` nor the table carries. The page side belongs to the unified
editor. Windows has the same host in `packages/layout/layouts/src/windows/ui/layout_manager/composer.ahk`,
which does not accept a source yet.

## Capability evidence and remaining consumers

The report covers macOS, Linux, Windows, the three driver emulators and web.
A preserved imported `.keylayout` reports `native` from the pure model; a
structured source reports the bundle export's `native` or `partial` with its
omissions. Either denotes the artifact format, not native execution evidence. The CLI's Linux and Windows routes report
`partial` with its actual projection losses or `unavailable` with the refusal
reason. The pure browser model reports `tooling_export_required` for Linux and Windows;
other unfinished routes report `exporter_not_implemented`. The preservation
route names edits it cannot compile. These are tool limitations, not claims that
the operating system cannot express a feature. The CLI and the editor's export
panel report `driver_macos` and `driver_linux` from the composer host route above
(`emulated`, or `partial` with the omissions: `driverOmissions` of the compiler, the
one list both use); Windows and web stay `unavailable` until they consume the source.

Next consumers must replace these conservative reports with measured per-feature
native/emulated/impossible results and golden vectors before enabling export.
The work still includes the single shared editor and its page side of the
source save, website embedding of the web emulation, the Windows host and its
emulation of the table, keyboard DLL and installer from the generated KLC, and
native loading proof of the generated bundle on a Mac. More detailed hardware,
printing/palette and NLS semantics should evolve through an explicit versioned
schema change if they cannot fit the declared records.

## The site's keyboard drawings

The keyboards of ergopti.fr no longer read this model: they draw each layout's
`.keylayout` with `@ergopti/keyviz` (`packages/layout/keyviz`; maintainer request,
2026-12-17). A layout source reaches the site through the `.keylayout` it
compiles to.

## A key's shortcut key

`keys.<physical>.shortcut_key = "KeyC"` makes every modifier combination of the
key that types no text act as the physical key C: a combination of Shift,
Control, Alt and Meta other than the text levels (Base, Shift, AltGr as Alt,
Shift+AltGr), and other than Control with Alt, which Windows reports for AltGr.
The text levels and the combination list have one owner,
`LayoutSource.TEXT_LEVELS` and `LayoutSource.shortcutKeyCombinations()` in
`packages/layout/editor/src/common/layout_composer/source_model.js`; the editor's layer selector reads
the same levels. An explicit `shortcuts[]` entry of the same combination wins.
Validation refuses a malformed key code and a key naming itself
(`source_shortcut_key_self`).

The emulation table expands it into one ordinary shortcut per combination, each
sending its own modifiers on the chosen key, so the drivers' existing shortcut
engines perform it on Windows, macOS and Linux (the shared vector « a key's
`shortcut_key` acts as another key… » in `emulation_vectors.json`).

The native exports carry it too (`tools/test/test-layout-shortcut-keys.cjs`
pins the goldens of `common/tests/corpus/layouts/source/shortcut_keys.toml`):

- macOS `.keylayout`: in every keyMap a shortcut combination selects, the key
  types what the named key types there, which is what macOS matches Command and
  Control shortcuts on. A layer requiring `meta` or `control` is changed in
  place; the combinations no layer selects get one more keyMap, after the
  others, with `baseMapSet`/`baseIndex` on the default keyMap and only these
  keys' rows (`source_compiler.js` `shortcutLevels`).
- Linux XKB: the same keyMap becomes the Control/Alt/Super level of
  `ERGOPTI_SEVEN_LEVEL`, whose `preserve` entries leave those modifiers to the
  application's shortcut match. XKB has that one level per key, so every
  Shift, Control, Alt and Super combination acts as the named key, Ctrl+Alt
  included (the emulation leaves Ctrl+Alt to AltGr); an application matching
  shortcuts by key code does not see it. The export's `limitations` say so.
- Windows KLC and DLL: Windows matches shortcuts on the virtual key, and kbd.h
  keys every character table by virtual key, so the key exchanges virtual keys
  with the key it names (`packages/layout/generator/src/common/kbd-dll/shortcut-keys.cjs`, one rule for the
  KLC generator and the DLL tables). Two keys naming each other exchange exactly;
  otherwise the named key takes the virtual key the claimer freed and its own
  shortcuts move, reported as `shortcut_key_displaces_virtual_key` with the
  report's `shortcut_keys.displaced`. A second key naming the same key
  (`shortcut_key_virtual_key_taken`) and a key or named key without a character
  row (`shortcut_key_not_a_character_key`) are refused; the KLC reasons end in
  `_in_klc`.

A named key that types nothing on that level is reported as
`shortcut_key_types_nothing_in_<format>`, and a combination a text layer answers
as `shortcut_level_types_text_in_<format>`; the driver's emulation performs both.
