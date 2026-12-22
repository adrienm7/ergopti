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

## Data

`_generated/engine/` holds two tables generated from the catalogue
(`catalogue/personal_files.lua` and `personal_info/defaults.lua`); never edit
them by hand. `tests/common/unit/` holds the cross-driver vectors: JSON tables
of input and expected result that the Windows, macOS, Linux and browser tests
replay.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:linux
```

The Linux suite runs the engine's unit tests and replays every vector; the
macOS suite (`npm run test:hs`) does the same through Hammerspoon's Lua, and
the Windows suite replays the vectors through its own engine.

## How to add…

- A collision or expansion case: add it to `tests/common/unit/vectors.json`;
  every engine replays it.
- A template placeholder: add it to `src/common/template/registry.lua` and a
  case to `tests/common/unit/template_vectors.json`.
- A matcher rule: change `src/common/matcher/init.lua` and pin it with a
  vector, since the Windows and browser engines must follow.

## Competitors

<!-- competitors:begin (generated from competitors.json) -->

Facts, sources and dates live in [competitors.json](competitors.json); edit it, then
run `node tools/codegen/codegen-competitors-readme.cjs`.

- **[Circut](https://circut.app/fr/)**, compared with Circut 1.0 (build 2000) on 2026-12-21 (macOS; proprietary, one-time €39 lifetime licence; 14-day free trial without account).
  - [Little Big Details](https://circut.app/fr/details/): 100+ one-line quality-of-life details (editor, palette, typing, variables, packs, import, sync, system); re-read when working on hotstrings, the palette, import or app polish.
  - [Testimonials](https://circut.app/fr/testimonials/): What users value: the missed-opportunity reminder that builds habits (« le coup de génie »), didactic onboarding, no truncation in WhatsApp, Messages and Things, keyboard-only UI, easy migration, local data.
  - [Changelog](https://circut.app/versions/): Anchored changelog; 1.0 (build 2000) ended the private beta.
  - [Launch article](https://jonathanlefevre.com/articles/circut-beta): Why the product exists and how the beta was run (October 2026).
  - Does better: Craft and polish: 100+ small details documented in one place, each one line.
  - Does better: The missed-opportunity reminder turns existing snippets into habits.
  - Does better: Didactic onboarding and migration from nine other tools.
  - Does better: No truncation in WhatsApp, Messages and Things (reported by users).
  - Taken: Typing reliability details (branch circut-typing)
  - Taken: Palette behaviour (branch circut-palette)
  - Taken: Editor details (branch circut-editor)
  - Taken: App polish (branch circut-polish)
  - Taken: Importers from other text expanders (branch migration-importers)
  - Taken: Shortcut sequences (branch shortcut-sequences)
  - Deliberate difference: Circut has no streaks or gamification, no AI, no account and no cloud of its own; Ergoptia ships local AI and typing metrics, so compare honestly on those axes.
  - Deliberate difference: Circut is macOS-only; Ergoptia covers Windows, macOS and Linux.
- **[Espanso](https://espanso.org/)**, compared with Espanso 2.4.1 (git tag) on 2026-12-21 (Windows, macOS, Linux; open-source, free (donations)).
  - Does better: One YAML config and a public package hub (Espanso Hub) for sharing snippet sets.
  - Deliberate difference: Espanso is configured in YAML files; Ergopti ships its catalogue and a menu, no file editing needed.
- **[TextExpander](https://textexpander.com/)**, compared with current release, no version shown on 2026-12-21 (macOS, Windows, web, iOS, Android; proprietary, free (5 active snippets); Pro $6/user/month and Business $12/user/month billed annually).
  - Does better: Team libraries and sharing for companies.
  - Deliberate difference: TextExpander is a cloud subscription; Ergopti is free and local.
- **[aText](https://www.trankynam.com/atext/)**, compared with aText 3.21 (macOS), 1.41 (Windows) on 2026-12-21 (macOS, Windows; proprietary, 21-day free trial; $4.99/year or $29.99 lifetime).
- **[Typinator](https://www.ergonis.com/products/typinator/)**, compared with current release, no version shown on 2026-12-21 (macOS, Windows, iOS; proprietary, from $39.99; Basic one-time Mac-only, Advanced/Business yearly).
- **[Beeftext](https://beeftext.org/)**, compared with Beeftext 16.0 (git tag) on 2026-12-21 (Windows; open-source, free).
- **[PhraseExpress](https://www.phraseexpress.com/)**, compared with PhraseExpress v18 on 2026-12-21 (Windows, macOS, iOS; proprietary, free for personal use; lifetime Standard/Professional/Enterprise licences).
- **[Text Blaze](https://blaze.today/)**, compared with web, no version on 2026-12-21 (web, Windows, macOS; proprietary, free; Pro $2.99/month billed yearly; Business $6.99/user/month billed yearly).
- **[Rocket Typist](https://witt-software.com/rockettypist/)**, compared with Rocket Typist 3.0 on 2026-12-21 (macOS, iOS; proprietary, free up to 10 snippets; Pro one-time in-app purchase (USD 19.95 on macOS)).
- **[Alfred (snippets)](https://www.alfredapp.com/)**, compared with Alfred 6 on 2026-12-21 (macOS; proprietary, core free; snippets need the Powerpack (£40)).
- **[Raycast](https://www.raycast.com/)**, compared with Raycast for Windows v2.18.1.0; Mac version not shown on 2026-12-21 (macOS, Windows, iOS; proprietary, free (snippets included); Pro from $8/month).
- **[AutoHotkey (hotstrings)](https://www.autohotkey.com/)**, compared with AutoHotkey v2.0.35 (git tag) on 2026-12-21 (Windows; open-source, free).
  - Deliberate difference: The Windows driver is built on AutoHotkey; the comparison is with writing hotstrings by hand in a script.
- **[macOS text replacements](https://support.apple.com/guide/mac-help/replace-text-punctuation-documents-mac-mh35735/mac)**, compared with macOS 27 on 2026-12-21 (macOS; proprietary, free (built into macOS)).

<!-- competitors:end -->
