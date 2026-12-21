<!-- packages/features/hotstrings/README.md -->

# @ergopti/hotstrings

The shared hotstring engine the macOS and Linux drivers run (matching,
cascades, templates, personal sources) and the cross-driver vectors every
engine replays.

## Purpose

A hotstring turns a typed trigger into its output. The macOS and Linux drivers
share this Lua engine: the matcher and its collision rules, the cascades, the
template placeholders, the personal and extension sources, the language packs
and the priority tiers. The Windows driver keeps its own AutoHotkey engine in
the app, and the browser runs `@ergopti/hotstrings-web`; both replay the same
vectors, so the four engines hold one contract.

The drivers still `require("hotstrings.engine.…")` and the tests still read
the vectors from the app's shared tree: `_shared/hotstrings/engine/` is a
generated mount of `src/common/` and `_generated/engine/`, and
`_shared/tests/corpus/hotstrings/` a mount of `tests/common/unit/`
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it. The
hotstring catalogue is the nested `@ergopti/hotstrings-catalog`
([catalog/README.md](catalog/README.md)), mounted at `_shared/hotstrings/data/`.

## Public API

The public entry is `src/common/matcher/init.lua`, the matcher the drivers
build their engine on. The other modules of `src/common/` (templates,
personal sources, languages, priorities, extensions) are required by the
drivers under the same `hotstrings.engine.` names as before the move.

### Web adapter: `@ergopti/hotstrings/web`

`src/web/index.js` turns the shipped catalogue into the `Hotstring[]` list
[`@ergopti/hotstrings-web`](../hotstrings-web/README.md)'s `HotstringMatcher`
takes. It maps data only: matching, case conforming, word starts, priorities,
placeholders and the Backspace undo stay in that engine. It reads the
projection of `_generated/web/catalogue/` (see Data), which the caller loads:
`index.json` first, then only the family files a selection needs.

```js
import { HotstringMatcher, ExpansionUndo, expandOutput } from '@ergopti/hotstrings-web';
import { defaultSelection, loadCatalogue, matcherOptions } from '@ergopti/hotstrings/web';

const index = await (await fetch(`${base}/index.json`)).json();
const selection = defaultSelection(index, 'recommended'); // Set of "family.section"
selection.delete('french_autocorrection.typos'); // a visitor switches a section off
const list = await loadCatalogue(index, selection, async (file) =>
	(await fetch(`${base}/${file}`)).json()
);
const matcher = new HotstringMatcher(list, matcherOptions(index));
const undo = new ExpansionUndo(); // the drivers' 500 ms Backspace window
// Then on each key, exactly as the hotstrings-web README shows: match, apply
// expandOutput(e.insert), record the undo, clear it on any other key.
```

- `defaultSelection(index, mode)`: `mode` `'default'` (what the drivers run
  out of the box: every bundled section ships off) or `'recommended'` (what
  « Restore recommended » turns on): a family's switch and its section's
  manifest row must both be on.
- `familySections(index, familyId)`: every `"family.section"` of a family, to
  switch a whole family (a menu category or a language pack) on or off.
- `familiesToLoad(index, selection)`: `[{ id, file, bytes }]`, the files to
  fetch; `loadCatalogue(index, selection, loadFamily)` fetches them through
  `loadFamily(file)` and returns the hotstrings.
- `catalogueHotstrings(index, families, selection)`: the same, synchronously,
  from family files already loaded (a `Map` or object keyed by family id).
- `matcherOptions(index)`: `{ terminators, consumed, magicKey }`, the drivers'
  default end characters (`Terminators.spec.js`) and magic key.
- Each hotstring is a hotstrings-web `Hotstring` plus `priority` (individual >
  section > file > source tier), `tags` `[family, "family.section"]` and
  `finalResult: true` for a `final_result` entry.
- `parseOutput(output, index.outputVocabulary)` and `toMatcherOutput(...)`:
  the drivers' output grammar (`{U+XXXX}`, `{{}`, `{}}`, `{name N}` keys,
  line breaks as Enter), ported from `_shared/platform/input/send_input.lua`;
  a catalogue output that presses a key is refused (none ships).
- Every function throws on another projection format, an unknown section, a
  missing family file or a family file that disagrees with the index.

The site builds with Vite, so it can import `@ergopti/hotstrings-web`'s
TypeScript sources. That package is outside the npm workspaces, so the site
needs a Vite alias (or a workspace entry) for the bare name; a browser cannot
import its `src/web/index.ts` without a build (its `./types.js` specifiers name
`.ts` files).

## Data

`_generated/engine/` holds two tables generated from the catalogue
(`catalogue/personal_files.lua` and `personal_info/defaults.lua`); never edit
them by hand. `tests/common/unit/` holds the cross-driver vectors: JSON tables
of input and expected result that the Windows, macOS, Linux and browser tests
replay.

`_generated/web/catalogue/` is the browser projection, written by
`node tools/build/gen-hotstrings-web-catalogue.cjs` from the same assembly as
the Studio's catalogue (`tools/codegen/codegen-hotstring-catalogue-js.cjs`:
the catalogue, its language packs and the Ergopti extension's bound files)
and from the feature manifest's defaults; never edit it by hand.
`index.json` (about 13 kB, 2 kB gzipped) lists every family and section with
its default and recommended state, priority, entry count, i18n key, language
and file size, plus the flag bits, end characters, magic key and output key
vocabulary. Each family is one file of `[trigger, output, flag bits]` rows
(from 0.8 kB for `english_magickey.json` to 36 kB for `magic_key.json`,
170 kB in all). `labels.json` holds the catalogue's own multilingual section
names, for a section without an i18n key.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:linux
```

The Linux suite runs the engine's unit tests and replays every vector; the
macOS suite (`npm run test:hs`) does the same through Hammerspoon's Lua, and
the Windows suite replays the vectors through its own engine.

The web adapter's tests run with Node alone on every platform:

```sh
node --test "packages/features/hotstrings/tests/web/unit/*.test.js"
```

They check that the committed projection is what the generator writes, that
every section keeps its manifest state, replay `output_token_vectors.json`
through the output grammar port, and type `catalogue_regression_vectors.json`
and `family_samples.json` on the projection through hotstrings-web's own
matcher, imported from its TypeScript sources (Node strips the types).

## What the browser cannot run

- **Dynamic hotstrings** (`dynamic_hotstrings`: dates, personal-information
  `@` prefixes) are computed at expansion time from system data and the
  user's file; the projection ships none. A simulation shows them with fixed
  example values the page passes (`expandOutput`'s `date` and `values`), from
  the personal-info first-boot placeholders of
  `catalog/common/personal_info/defaults.json`, never the visitor's own data.
- **Rules the drivers apply in code** (`driverRule: true` in the index:
  `distances_reduction.space_around_symbols`, `rolls.chevron_equal`,
  `rolls.hashtag_quote`) have no entries; the page says they are not emulated.
- **Cascades and `final_result`**: hotstrings-web matches the text before the
  caret, so an output always chains with what follows, without the drivers'
  `cascade_max_arrows` bound, and a `finalResult` entry's output is matched
  again (`final_result_vectors.json`: 6 of 10 explicit vectors pass through
  hotstrings-web; the four that fail need `final_result`).
- **Time gates and delays** (`time_activation_seconds`, `delay`): the drivers
  fire a section only within its typing window; the browser fires at once.
- **Output keys** (`{Left}`, `{Enter}`, a line break): the drivers press real
  keys; a text field cannot, so such an output is refused (none ships).
- **The selection, the clipboard and LLM features** (`{selection}`, AI
  previews and rewrites) read the OS; a page passes an example selection to
  `expandOutput` or shows a recorded result.

## How to add…

- A collision or expansion case: add it to `tests/common/unit/vectors.json`;
  every engine replays it.
- A template placeholder: add it to `src/common/template/registry.lua` and a
  case to `tests/common/unit/template_vectors.json`.
- A matcher rule: change `src/common/matcher/init.lua` and pin it with a
  vector, since the Windows and browser engines must follow.
- A hotstring the browser must type the drivers' way: nothing to do on the
  web side; run `node tools/build/gen-hotstrings-web-catalogue.cjs` (or
  `npm run gen`) after editing the catalogue, and the drift test fails until
  the projection is rewritten.
