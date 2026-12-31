<!-- docs/plans/shared-core-layouts.md -->

# Shared core: the layout engines

Part of the shared-core plan (`docs/plans/shared-core.md` on branch
`shared-core-study`). Maintainer decision of 27 December 2026, 20:44 and 21:00
Paris: every engine is written once, in the Rust core
(`packages/core/ergopti-core`), and each system keeps only its adapter. This
file covers the layout engines: what is written more than once, the shared
vectors each copy replays, the differences decided, and the order in which
the copies are replaced. Inventory taken on 27 December 2026 at about 21:15
Paris, from `origin/dev` 7d751e4b.

## 1. What is written more than once

Paths are the package side; `apps/ergoptia/src/common/layouts/` is a mount of
`packages/layout/layouts/src/common/`.

### Reading a macOS .keylayout

| Copy                                                     | Language   | Produces                            | Vectors replayed                                  |
| -------------------------------------------------------- | ---------- | ----------------------------------- | ------------------------------------------------- |
| `layouts/src/common/engine/composer/keylayout.lua`       | Lua        | canonical form, schema 1            | `keylayout/edge_cases.json`, `composed.canonical` |
| `layouts/src/windows/engine/keylayout/parser.ahk`        | AutoHotkey | canonical form                      | the same                                          |
| `editor/src/common/layout_composer/composer_model.js`    | JavaScript | composer model (canonical included) | the same, plus `composer-reader-parity.cjs`       |
| `keyviz/src/common/keylayout.js`                         | JavaScript | its own model (imports nothing)     | the same, through `test-keyviz-keylayout-parity`  |
| `generator/src/linux/xkb_generation/keylayout_to_xkb.py` | Python     | canonical form (build time)         | the same, `test-keylayout-canonical-parity.cjs`   |
| `generator/src/common/utilities/keylayout_extraction.py` | Python     | one symbol by regular expression    | none                                              |
| `apps/ergoptia/src/android/src/keyboard/Keylayout.java`  | Java       | the phones' rows and dead JSON      | none (EngineCheck compares it with the library)   |

The resolve helpers of the canonical form (`key_map_index`, `key_entry`,
`resolve`) are written again in `keylayout_emulation.lua`, `xkb_converter.lua`,
`keylayout_rows.lua`, `windows-keyboard-layout.cjs` and `keylayout_model.js`.

### Writing layout formats

- .keylayout: `composer_model.js` (`serialize`, `keyboardId`),
  `source_compiler.js` (`compileKeylayout`), `keylayout_rows.lua` (`apply`,
  `keyboard_id`, `rename`), and the Python build tools
  (`keylayout_modification.py`, `keylayout_plus_creation.py`, `keyboard_id.py`).
  The Python keyboard id is random; Lua and JavaScript derive it from the name.
- XKB symbols and Compose: `xkb_converter.lua` and `keylayout_to_xkb.py`, held
  byte for byte by `test-keylayout-canonical-parity.cjs`.
- KLC: JavaScript only (`windows-keyboard-layout.cjs` writes,
  `kbd-dll/klc.cjs` and `analyzer/src/common/layout_formats.js` read, with two
  dead-key naming rules).
- XKB read: `layouts/src/linux/engine/xkb_keymap.lua` (runtime),
  `tools/build/imports/import-xkb-layouts.cjs` and `layout_formats.js` (`fromXkb`).
- The phones' rows and dead JSON: written by `make-assets.mjs` from the
  analyzer's data, read by `Layout.java` and `Layout.swift`. keyboard-speed
  (session_01QZ6UFHeDw6k626dApb2NSt) replaced its JSON on Android by packs that
  `Packs.java` reads without a JSON parser: that format is its own, and it moves
  to the core only with that session's agreement.
- .kcm (Android key character maps): nothing reads or writes them.

### Dead keys

- The dead-key state machine of a .keylayout: `keylayout_emulation.lua`
  (`step`), `keylayout_model.js` (`step`), `composer_model.js` (`step`),
  `parser.ahk` (`Keylayout_Step`).
- Chains and longest sequences: `dead_key_chains.lua`, `xkb_converter.lua`,
  `keylayout_to_xkb.py`.
- Dead rules of the source format: `source_emulation.lua`, `source_emulation.js`,
  `source_emulation.ahk`.
- The phones: `Layout.java` (`after`, `layer`, `combined`) and `Layout.swift`
  (`value(_:after:)`, `combined`, `isLayer`).
- A different rule: `layout_formats.js` (`composeAccent`, `accentedKeysym`)
  composes by NFC; `analysis_engine.js` has its own `deadRules`.

### Emulating a layout over the installed one

- Level selection: `combo_key` (Lua), `comboKey` (JavaScript), and the keyMap
  index in Lua, JavaScript, AutoHotkey, Python and keyviz.
- A press under the [layout] options: `keylayout_emulation.lua` (`decide`),
  `keylayout_emulation.js` (`decide`), `emulation.ahk`
  (`KeylayoutEmulation_Press`).
- The source format: `source_emulation.lua`, `source_emulation.js`,
  `source_emulation.ahk` (`press`, `release`).
- The phones: `Layout.at` and `Layout.value(_:_:)`, which give the simple
  capital when the Shift cell is empty; Android's physical keyboard applies
  Caps Lock to a letter in `Clavier.onKeyDown`.

### The case of a word

- Selection actions on the computers: `common/core/text/engine/unicode_case`
  (Lua, the complete Unicode mappings) and `hotstrings/src/windows/engine/text_case.ahk`
  (the system's simple mappings).
- Shift on a word on the phones: `Casing.swift` (`upper`, `lower`, `next`),
  `Hotstrings.java` (`upper`, `lower`) with `Words.recased`, and a third rule in
  Android's `Selected.turned` for the tip strip.
- Mappings kept only when the length stays: `caps_word.js`,
  `shortcut_typing.js`, `matcher.ts`, `utils_core.lua` (ASCII outside its own
  table), `learned_host.lua`, `LearnedHost.java`.
- Hotstring template filters: `casing.lua`, `filters.lua`, `casing.ahk`.

### The analyzer

JavaScript only (`analysis_engine.js`, `analyser_scores.js`,
`optimizer_core.js`): no measure has a second copy. The drivers' same-finger
streaks (`walker.lua`, `events.ahk`) are a metrics engine; both take a key's
finger from `azerty.json`, Windows through the generated `finger_map.ahk`.

## 2. Shared vectors

Already shared, and replayed by the computer copies: `keylayout/edge_cases.json`,
`keylayout/composed.canonical.json`, `keylayout/xkb_conversion_vectors.json`,
`layouts/keylayout_vectors.json`, `layouts/emulation*_vectors.json`,
`layouts/source/*`, `layouts/composer/*`, `layouts/row_options_vectors.json`,
`layouts/number_row_policy.json`, `layouts/layout_rows.json` and
`text_case/vectors.json`.

Added with this file:

- `layouts/app_layout_vectors.json`: the phones' reading of a layout (a key at
  a level, how a value is drawn, a dead key then a value, which dead key opens
  a layer, AltGr, the keys a small keyboard keeps). Replayed by
  `AppLayoutTest.java` and `AppLayoutTests.swift`; gate
  `test-app-layout-vectors.cjs`.
- `text_case/vectors.json` gains `next` (Shift held on a word or a selection),
  and the phones now replay its upper, lower and next columns
  (`TextCaseTest.java`, `TextCaseTests.swift`).

Replayed on the shared `keylayout/edge_cases.json` fixtures (a one-off run on
27 December), Android's `Keylayout.java` reads no key at all from the fixture
with every feature (base keyMapSets, duplicates, entities, comments), and it
reads 3 of the 9 files the canonical reader refuses (no layout marked first,
an undefined keyMapSet, an unknown modifier token). It is replaced by
the canonical reader followed by the phones' conversion (section 4, step 3),
not given vectors of its own.

Still without a vector: Android's `Keylayout.java` (EngineCheck only compares
its output with the library's), `keylayout_extraction.py`, the KLC and XKB
readers of `layout_formats.js` and its NFC composition.

## 3. Differences decided

The most useful behavior wins, and the vectors state it.

1. **Dead key then a key on Android.** The rule was written inline in
   `Clavier.value`; it is now `Layout.combined`, the rule of `Layout.swift`:
   their combination, else what the dead key writes alone, then the key.
2. **Shift on a word.** The shared rule is the computers' `title_rule` (a word
   starts after white space or a dash, an apostrophe stays inside it, a digraph
   takes its title form) with the complete Unicode mappings: straße gives
   STRASSE, a final sigma is ς. The phones keep a mapping only when the length
   stays, so the cursor never moves; the core returns the cursor's place
   instead, and the phones lose that limit when they call it.
   `phone_differences` lists the ten results that differ today, with what the
   phones give, and only shrinks.
3. **Android's tip strip** (`Selected.turned`) capitalizes after an
   apostrophe, follows the device language and uses the title form: it is
   replaced by the shared rule.
4. **A key's Shift level** keeps the simple capital, one character for one key
   (ß, ŉ and ﬁ stay as they are), on every system.
5. **Drawn values** lose spaces, tabs and line breaks around them: control
   characters are no part of a drawn value on either phone.

## 4. Order of migration into the core

Each step lands with its vectors passing in the core and in every adapter, and
deletes the copies it replaces in the same branch.

1. Casing (`upper`, `lower`, `title`, `toggle_*`, `next`): the smallest engine,
   five copies, vectors complete.
2. The phones' layout reading (`app_layout_vectors.json`).
3. The canonical .keylayout reader, then the resolve helpers and the dead-key
   step, replacing the Lua, AutoHotkey, JavaScript and Java readers (Python
   stays a build tool and replays the same vectors).
4. Emulation (`decide`, `press`, `release`) on the computers and the site.
5. The format writers (keylayout, XKB, Compose, KLC).

Measure each step: time per key on the key path, startup, library size;
nothing may be slower than the copy it replaces.
