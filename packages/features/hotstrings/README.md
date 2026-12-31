<!-- packages/features/hotstrings/README.md -->

# @ergopti/hotstrings

The hotstrings of Ergopti in a web page: French and English autocorrection, abbreviations, emoji and symbols.

A hotstring replaces what was just typed: `etait` becomes `était`, `:tada:` becomes 🎉. This package gives over 7,000 of
them to [`@ergopti/hotstrings-web`](https://github.com/adrienm7/ergopti/tree/main/packages/features/hotstrings/web),
the engine that matches and types them. They are in small files by family, so a page loads only those it uses.

```sh
npm install @ergopti/hotstrings @ergopti/hotstrings-web
```

<!-- example -->

```js
import { readFile } from 'node:fs/promises';
import { HotstringMatcher } from '@ergopti/hotstrings-web';
import { defaultSelection, loadCatalogue, matcherOptions } from '@ergopti/hotstrings/web';

// In a page, fetch() the same files from where you serve them.
const load = async (/** @type {string} */ file) => {
	const url = import.meta.resolve(`@ergopti/hotstrings/web/catalogue/${file}`);
	return JSON.parse(await readFile(new URL(url), 'utf8'));
};

const index = await load('index.json');
const hotstrings = await loadCatalogue(index, defaultSelection(index, 'recommended'), load);
const matcher = new HotstringMatcher(hotstrings, matcherOptions(index));

const typed = matcher.match('Il etait', ' ');
console.log(JSON.stringify(typed?.insert));
```

It prints:

```text
"était "
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Licenses

The code and the hotstrings are under the MIT license, except three families of data:

- The forgotten French accents (`french_autocorrection.forgotten_accents` and its `common` twin): CC BY-SA 4.0,
  from [Lexique](https://www.lexique.org).
- The Typst symbol names: Apache 2.0, from [codex](https://github.com/typst/codex).
- The emoji codes: MIT, shared with [gemoji](https://github.com/wooorm/gemoji).

The `NOTICE.txt` of the package holds the texts, and `section_licenses.json` the same list for a program.

## Purpose

A hotstring turns a typed trigger into its output. The macOS and Linux drivers
share this Lua engine: the matcher and its collision rules, the cascades, the
template placeholders, the personal and extension sources, the language packs
and the priority tiers. `src/<os>/` holds each driver's side: how it loads the
rules, watches the keys and types the output. The Windows side is an AutoHotkey
engine of its own, and the browser runs `@ergopti/hotstrings-web`; both replay
the same vectors, so the four engines hold one contract. `src/android/engine` and
`src/ios/engine` read and write the personal file of a computer for the phone
keyboards, on `phone_exchange.cases.json`, which the computers replay too; the
phones match with an engine of their app. The hotstring menus,
the editor and the palette are views and stay in the app.

The drivers still `require("hotstrings.engine.…")` and the tests still read
the vectors from the app's shared tree: `common/hotstrings/engine/` is a
generated mount of `src/common/` and `_generated/engine/`, and
`common/tests/corpus/hotstrings/` a mount of `tests/common/unit/`; each
driver's `hotstrings/engine/` and `hotstrings/adapters/` are mounts of `src/<os>/`
(manifest/paths.json `mounts`, restructure plan section 9.12). Edit the files
here, never the mount; `npm run gen` and the pre-commit hook rewrite it. The
hotstring catalog is the nested `@ergopti/hotstrings-catalog`
([catalog/README.md](catalog/README.md)), mounted at `common/hotstrings/data/`.

## Public API

The public entry is `src/common/matcher/init.lua`, the matcher the drivers
build their engine on. The other modules of `src/common/` (templates,
personal sources, languages, priorities, extensions) are required by the
drivers under the same `hotstrings.engine.` names as before the move.

### Web adapter: `@ergopti/hotstrings/web`

`src/web/index.js` turns the shipped catalog into the `Hotstring[]` list
[`@ergopti/hotstrings-web`](./web/README.md)'s `HotstringMatcher`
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
  line breaks as Enter), ported from `common/platform/input/send_input.lua`;
  a catalog output that presses a key is refused (none ships).
- Every function throws on another projection format, an unknown section, a
  missing family file or a family file that disagrees with the index.

The site builds with Vite, so it can import `@ergopti/hotstrings-web`'s
TypeScript sources. That package is outside the npm workspaces, so the site
needs a Vite alias (or a workspace entry) for the bare name; a browser cannot
import its `src/web/index.ts` without a build (its `./types.js` specifiers name
`.ts` files).

## Data

`_generated/engine/` holds two tables generated from the catalog
(`catalogue/personal_files.lua` and `personal_info/defaults.lua`); never edit
them by hand. `tests/common/unit/` holds the cross-driver vectors: JSON tables
of input and expected result that the Windows, macOS, Linux and browser tests
replay.

`_generated/web/catalogue/` is the browser projection, written by
`node tools/build/gen-hotstrings-web-catalogue.cjs` from the same assembly as
the Studio's catalog (`tools/codegen/hotstrings/codegen-hotstring-catalogue-js.cjs`:
the catalog, its language packs and the Ergopti extension's bound files)
and from the feature manifest's defaults; never edit it by hand.
`index.json` (about 13 kB, 2 kB gzipped) lists every family and section with
its default and recommended state, priority, entry count, i18n key, language
and file size, plus the flag bits, end characters, magic key and output key
vocabulary. Each family is one file of `[trigger, output, flag bits]` rows
(from 0.8 kB for `english_magickey.json` to 36 kB for `magic_key.json`,
170 kB in all). `labels.json` holds the catalog's own multilingual section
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
every section keeps its manifest state, replay `output_token.cases.json`
through the output grammar port, and type `catalogue_regression.cases.json`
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
  again (`final_result.cases.json`: 6 of 10 explicit vectors pass through
  hotstrings-web; the four that fail need `final_result`).
- **Time gates and delays** (`time_activation_seconds`, `delay`): the drivers
  fire a section only within its typing window; the browser fires at once.
- **Output keys** (`{Left}`, `{Enter}`, a line break): the drivers press real
  keys; a text field cannot, so such an output is refused (none ships).
- **The selection, the clipboard and LLM features** (`{selection}`, AI
  previews and rewrites) read the OS; a page passes an example selection to
  `expandOutput` or shows a recorded result.

## How to add…

- A collision or expansion case: add it to `tests/common/unit/matcher.cases.json`;
  every engine replays it.
- A template placeholder: add it to `src/common/template/registry.lua` and a
  case to `tests/common/unit/template.cases.json`.
- A matcher rule: change `src/common/matcher/init.lua` and pin it with a
  vector, since the Windows and browser engines must follow.
- A hotstring the browser must type the drivers' way: nothing to do on the
  web side; run `node tools/build/gen-hotstrings-web-catalogue.cjs` (or
  `npm run gen`) after editing the catalog, and the drift test fails until
  the projection is rewritten.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/repository/codegen-competitors-readme.cjs`.

- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime license; 14-day free trial without account).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: Craft and polish: 100+ small details documented in one place, each one line.
  - Does better: The missed-opportunity reminder turns existing snippets into habits.
  - Does better: Didactic onboarding and migration from nine other tools.
  - Does better: No truncation in WhatsApp, Messages and Things (reported by users).
  - Taken: Typing reliability details (branch circut-typing)
  - Taken: Palette behavior (branch circut-palette)
  - Taken: Editor details (branch circut-editor)
  - Taken: App polish (branch circut-polish)
  - Taken: Importers from other text expanders (branch migration-importers)
  - Taken: Shortcut sequences (branch shortcut-sequences)
  - Deliberate difference: Circut has no streaks or gamification, no AI, no account and no cloud of its own; Ergoptia ships local AI and typing metrics, so compare honestly on those axes.
  - Deliberate difference: Circut is macOS-only; Ergoptia covers Windows, macOS and Linux.
- **[Espanso](https://espanso.org/)**, compared with Espanso 2.4.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free (donations)).
  - The leading open-source cross-platform text expander.
  - [Match basics](https://espanso.org/docs/matches/basics/): Trigger, word boundary and case propagation rules
  - [Configuration options](https://espanso.org/docs/configuration/options/): Separators, Backspace handling, backends and timing defaults
  - [Regex triggers](https://espanso.org/docs/matches/regex-triggers/): Regex buffer limit and named groups
  - [Linux install](https://espanso.org/docs/install/linux/): evdev and Wayland caveats
  - Does better: One YAML config and a public package hub (Espanso Hub) for sharing snippet sets.
  - Does better: Counts the no-break space U+00A0 as a word separator, so a word trigger fires after it.
  - Does better: Offers fill-in forms that ask for fields during expansion.
  - Does better: Has a search bar to pick a snippet by name.
  - Does better: Supports regex triggers.
  - Does better: Switches automatically to clipboard paste for long replacements.
  - Does better: A shared package hub and plain YAML files that are easy to version and share.
  - Does better: Forms, scripts and per-app configurations for advanced snippets.
  - Taken: Hotstring case-conformance and word-boundary vectors (branch research-software)
  - Deliberate difference: Espanso is configured in YAML files; Ergoptia ships its catalog and a menu, no file editing needed.
  - Deliberate difference: Plain triggers fire inside words by default; Ergoptia sets word-start rules per catalog entry.
  - Deliberate difference: The output of an expansion never triggers another match.
  - Deliberate difference: Linux support reads evdev and writes uinput, and Wayland is labeled experimental.
  - Deliberate difference: Non-US layouts must be declared in keyboard_layout on Linux.
  - Deliberate difference: Ergoptia ships curated French and English hotstring catalogs and autocorrection out of the box, tuned for typing flow rather than snippet libraries.
  - Deliberate difference: It also handles keys (tap-holds, layers) and gestures, which Espanso does not.
- **[TextExpander](https://textexpander.com/)**, compared with current release, no version shown on 2026-12-21 (macOS, Windows, web, iOS, Android; proprietary, free (5 active snippets); Pro $6/user/month and Business $12/user/month billed annually).
  - A commercial snippet manager aimed at teams.
  - [Expansion settings](https://textexpander.com/learn/using/preferences/expansion-settings): Expansion modes, delimiters, case and app scope
  - [Preventing expansion](https://textexpander.com/learn/using/snippets/expanding-snippets/preventing-expansion): Key log reset rules
  - [Advanced functions](https://textexpander.com/learn/using/snippets/more-advanced-functions): Cursor macro, fill-ins and script snippets
  - Does better: Team libraries and sharing for companies.
  - Does better: Offers fill-in fields inside snippets.
  - Does better: Has a snippet search UI.
  - Does better: Team sharing, administration and a polished cross-device experience, including mobile.
  - Does better: Built-in AI help to write and find snippets.
  - Deliberate difference: TextExpander is a cloud subscription; Ergoptia is free and local.
  - Deliberate difference: It is a cloud-account product aimed at teams.
  - Deliberate difference: Ergoptia is free, open source and local-first: no account, and typing data stays on the machine.
  - Deliberate difference: It runs on Linux, which TextExpander does not.
- **[aText](https://www.trankynam.com/atext/)**, compared with aText 3.21 (macOS), 1.41 (Windows) on 2026-12-21 (macOS, Windows; proprietary, 21-day free trial; $4.99/year or $29.99 lifetime).
  - A very low-cost text expander.
  - [aText documentation](https://trankynam.com/atext/doc/): Expansion, boundary, clipboard and Secure Input behavior
  - [aText site](https://www.trankynam.com/atext/): Auto-correction and sync features
  - [Third-party listing](https://techyorker.com/products/atext/): Price figures
  - Does better: Can insert long text through the clipboard automatically.
  - Does better: Has a snippet search hotkey.
  - Does better: Inexpensive and simple on both Windows and macOS.
  - Deliberate difference: Boundary and expansion rules are set per group rather than per entry.
  - Deliberate difference: Ergoptia is free, open source, available on Linux, and ships curated catalogs instead of an empty snippet list.
- **[Typinator](https://www.ergonis.com/products/typinator/)**, compared with current release, no version shown on 2026-12-21 (macOS, Windows, iOS; proprietary, from $39.99; Basic one-time Mac-only, Advanced/Business yearly).
  - A commercial text expander for Mac, Windows and iOS.
  - [Word break or match](https://help.typinator.ergonis.com/hc/en-us/articles/22937741557020-When-to-Use-Expand-at-Word-Break-or-Expand-on-Match): Boundary options (search extract of the help center)
  - [Case options](https://help.typinator.ergonis.com/hc/en-us/articles/22938474545180): Case matching modes (search extract)
  - [Set settings](https://help.typinator.ergonis.com/hc/en-us/articles/23136850315292-Set-specific-settings-in-Typinator): Per-set defaults (search extract)
  - [Typinator 6.0 (TidBITS)](https://tidbits.com/?p=14842): Regex abbreviations
  - Does better: Supports regex abbreviations on Mac.
  - Does better: Imports snippets from aText and TextExpander.
  - Does better: Offers fill-in forms.
  - Does better: Expands rich content (images, formulas, dates) and runs on iOS.
  - Deliberate difference: The Windows release is new, and its feature parity with the Mac version is not documented.
  - Deliberate difference: Ergoptia is free and open source, runs on Linux, and also handles keys and gestures.
- **[Beeftext](https://beeftext.org/)**, compared with Beeftext 16.0 (git tag) on 2026-12-21 (Windows; open-source, free).
  - A free, simple text expander for Windows.
  - [Beeftext wiki](https://github.com/xmichelo/Beeftext/wiki): Matching modes and clipboard variable
  - [Maintenance mode notice](https://github.com/xmichelo/Beeftext/wiki/Beeftext-is-now-in-maintenance-mode): Project status
  - [PCWorld review](https://www.pcworld.com/article/3629630/beeftext-free-windows-text-tool-will-change-the-way-you-type.html): Summary of the user manual and release notes
  - Does better: Very simple GUI for a personal snippet list.
  - Deliberate difference: It never types the output, unlike Ergoptia which types keystrokes.
  - Deliberate difference: Ergoptia adds curated catalogs, autocorrection and key features, and runs on macOS and Linux.
- **[PhraseExpress](https://www.phraseexpress.com/)**, compared with PhraseExpress v18 on 2026-12-21 (Windows, macOS, iOS; proprietary, free for personal use; lifetime Standard/Professional/Enterprise licenses).
  - A feature-rich commercial text expander.
  - [Autotext trigger options](https://phraseexpress.com/doc/edit/trigger): Length limit, boundary, confirmation and case options
  - [FAQ](https://phraseexpress.com/faq): Output methods and licensing (search extract)
  - Does better: Can ask for confirmation before expanding.
  - Does better: Offers fill-in forms.
  - Does better: Free for personal use with many integrations, including cloud and local AI models.
  - Does better: Mature tooling for organizations.
  - Deliberate difference: The macOS edition supports only a subset of the Windows features.
  - Deliberate difference: Ergoptia is open source, local-first and also on Linux, with keyboard features beyond text.
- **[Text Blaze](https://blaze.today/)**, compared with web, no version on 2026-12-21 (web, Windows, macOS; proprietary, free; Pro $2.99/month billed yearly; Business $6.99/user/month billed yearly).
- **[Rocket Typist](https://witt-software.com/rockettypist/)**, compared with Rocket Typist 3.0 on 2026-12-21 (macOS, iOS; proprietary, free up to 10 snippets; Pro one-time in-app purchase (USD 19.95 on macOS)).
- **[Alfred (snippets)](https://www.alfredapp.com/)**, compared with Alfred 6 on 2026-12-21 (macOS; proprietary, core free; snippets need the Powerpack (£40)).
  - [Snippets help](https://www.alfredapp.com/help/features/snippets/): Auto-expansion, keyword case and secure fields
  - [Powerpack](https://www.alfredapp.com/powerpack/): Price of the paid tier that includes auto-expansion
  - Does better: Never expands in secure password fields on its platform.
  - Does better: Has a snippet search window.
  - Deliberate difference: Snippets are part of a launcher rather than a keyboard driver.
- **[Raycast](https://www.raycast.com/)**, compared with Raycast for Windows v2.18.1.0; Mac version not shown on 2026-12-21 (macOS, Windows, iOS; proprietary, free (snippets included); Pro from $8/month).
  - A launcher whose snippets come free with it.
  - [Snippets manual](https://manual.raycast.com/snippets.md): Expansion modes, timing, exclusions and import
  - [Windows changelog v0.58](https://www.raycast.com/changelog/windows/4): Removal of the expand-within-words toggle on Windows
  - [Windows 2.0](https://www.raycast.com/changelog/windows/2-0): Windows general availability
  - [Pricing](https://www.raycast.com/pricing): Free and Pro plans
  - Does better: Imports snippets from several other expanders.
  - Does better: Excludes password managers by default.
  - Does better: Has a snippet search window.
  - Does better: Snippets live inside a launcher with many other productivity extensions.
  - Does better: Dynamic placeholders and per-app exclusions with no setup.
  - Deliberate difference: Snippets are part of a launcher, and in-word expansion differs between Mac and Windows.
  - Deliberate difference: Ergoptia focuses on typing itself: hotstrings, autocorrection, predictions, tap-holds and metrics.
  - Deliberate difference: It is open source and runs on Linux.
- **[AutoHotkey](https://www.autohotkey.com/)**, compared with AutoHotkey v2.0.35 (git tag) on 2026-12-21 (Windows; open-source, free).
  - The Windows automation language Ergoptia itself uses on Windows.
  - [Hotstrings](https://www.autohotkey.com/docs/v2/Hotstrings.htm): End characters, options, case conformity and reset rules
  - [Hotstring function](https://www.autohotkey.com/docs/v2/lib/Hotstring.htm): Runtime options such as EndChars and MouseReset
  - [Changelog](https://www.autohotkey.com/docs/v2/ChangeLog.htm): Hotstring fixes useful as test cases
  - [Buffered hotstrings (forum)](https://www.autohotkey.com/boards/viewtopic.php?p=549479): Community workaround for keys typed during expansion
  - [TapHoldManager](https://github.com/evilC/TapHoldManager): Community tap-hold library used by the remapper entry
  - Does better: A complete scripting language: anything scriptable on Windows can be built with it.
  - Does better: A very large community and decades of examples.
  - Taken: Hotstring case-conformance and word-boundary vectors (branch research-software)
  - Deliberate difference: The Windows driver is built on AutoHotkey; the comparison is with writing hotstrings by hand in a script.
  - Deliberate difference: The ending-character set is global rather than per entry.
  - Deliberate difference: Keys typed between the automatic backspaces and the send can land inside the output; a community library takes over erasing and sending to avoid it.
  - Deliberate difference: It is Ergoptia's own Windows engine, so its hotstring semantics shape the Windows driver.
  - Deliberate difference: Ergoptia is a finished, tested application on top of it: no script to write, and the same features on macOS and Linux.
- **[macOS text replacements](https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac)**, compared with macOS 27 on 2026-12-21 (macOS; proprietary, free (built into macOS)).
  - [Apple support](https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac): Where replacements live and which apps apply them
  - [Obsidian forum](https://forum.obsidian.md/t/macos-text-replacement-doesnt-work/1269): Electron app without support
  - [Mozilla bug](https://bugzilla.mozilla.org/show_bug.cgi?id=1149826): Historical Firefox lack of support
  - [MacStadium blog](https://www.macstadium.com/blog/science-confirmed-text-replacements-do-not-sync): iCloud sync reliability
  - Deliberate difference: The exact trigger rule is not documented by Apple.
  - Deliberate difference: It is an OS service rather than a keyboard hook, so it depends on each app.

<!-- competitors:end -->
