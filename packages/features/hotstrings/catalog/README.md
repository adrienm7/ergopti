<!-- packages/features/hotstrings/catalog/README.md -->

# @ergopti/hotstrings-catalog

Over 7,000 text replacements, for any text expander.

- **French**: forgotten accents, typos, ligatures, hyphens, everyday and office abbreviations.
- **English**: common misspellings, contractions, abbreviations.
- **Every language**: brands and acronyms, emoji by their `:name:`, symbols by their Typst name, superscripts.
- **Credited**: each section says its license and where it comes from.

It is data and two functions for Node, to export to your own tool or to study. To expand text in a web page,
take `@ergopti/hotstrings`, which gives the same hotstrings to an engine.

```sh
npm install @ergopti/hotstrings-catalog
```

<!-- example -->

```js
import { listSections, readSection } from '@ergopti/hotstrings-catalog';

for (const { id, count, license } of listSections('en')) console.log(id, count > 0, license);

const accents = readSection('french_autocorrection.forgotten_accents');
const etait = accents.find(({ trigger }) => trigger === 'etait');
console.log(etait?.trigger, '→', etait?.output);

const symbols = readSection('magic_key.text_expansion_symbols_typst');
console.log(symbols.find(({ trigger }) => trigger === '$alpha$')?.output);
```

It prints:

```text
english_autocorrection.contractions true MIT
english_autocorrection.misspellings true MIT
english_magickey.abbreviations true MIT
etait → était
α
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

## Licenses

The code and the hotstrings are under the MIT license, except these sections. The texts are in the `NOTICE.txt` of
the package, and `listSections()` gives the credit of each.

| Section                                                          | License      | Comes from                                                            |
| ---------------------------------------------------------------- | ------------ | --------------------------------------------------------------------- |
| `french_autocorrection.forgotten_accents` and its `_shared` twin | CC BY-SA 4.0 | Selected from [Lexique 4.10](https://www.lexique.org)                 |
| `magic_key.text_expansion_symbols_typst`                         | Apache 2.0   | The names of [codex](https://github.com/typst/codex), Typst's symbols |
| `magic_key.text_expansion_emoji_shortcodes`                      | MIT          | Most names are those of [gemoji](https://github.com/wooorm/gemoji)    |

CC BY-SA asks you to publish what you make of those two sections under the same license. Leave them out if you
cannot: no other section depends on them.

## Purpose

The hand-edited hotstring data of Ergopti, usable without any engine (an
export to another expander can read it). The Windows, macOS and Linux
drivers, the browser engine and the site all read it; the engines live in
`@ergopti/hotstrings` and in the app, and they read this catalogue, never the
reverse.

The drivers and the site still read it from the app's shared tree:
`_shared/hotstrings/data/` is a generated mount of `common/` (with the
Windows ports of `../src/windows/data/`), and
`_shared/hotstrings/data/catalogue/<language>/` a mount of
`languages/<language>/` (manifest/paths.json `mounts`, restructure plan
section 9.12). Edit the files here, never the mount; `npm run gen` and the
pre-commit hook rewrite it.

## Public API

The public entry is `common/catalogue/_index.toml`: it orders the
categories and declares the language packs. Every other file is addressed by
its path below this folder.

npm receives two functions, kept in `../src/node/` because this folder holds
data alone, and the TOML files, at `@ergopti/hotstrings-catalog/common/…` and
`…/languages/…`:

- `listSections(language)`: each section with its `id`, `language`, `title` in 21
  languages, `count`, `license`, `credit` and `url`. `null` lists those valid in
  every language.
- `readSection(id)`: its hotstrings, each with `trigger`, `output` (plain text),
  `wordStart`, `immediate`, `caseSensitive`, `conformCase` and `conflicts`, the
  languages in which the trigger is part of a word.

## Data

- `common/catalogue/`: the rules valid in every language (`autocorrection.toml`,
  `magickey.toml`), the category order and packs (`_index.toml`), the delay
  and color defaults (`defaults.toml`), the collision priority tiers
  (`priority.json`, `collision_allowlist.json`), the personal-file policy
  (`personal_files.json`) and the schema of every TOML file (`schema.md`).
- `languages/french/`, `languages/english/`: each pack's `autocorrection.toml`
  and `magickey.toml`.
- `../src/node/section_licenses.json`: the sections built from data of others,
  with their license and credit. A new one is written there before it ships.
- The English section `misspellings` was written for this project, so it has no
  license of its own. The large Debian word lists, Lexique and Norvig's web word
  counts only served to choose and check its entries; nothing is copied from them.
- `common/autocorrection/`: the migration of the former common
  autocorrection file. `common/personal_info/`: the personal-info fields,
  their first-boot placeholders and preview vectors.
- `common/magic_key.json`, `common/studio_hotstrings.json`,
  `common/template_variables.json`: the magic key's rules, the Studio's
  hotstrings and the template variables.
- `common/function_words.json`: the small words of five languages that say which
  one a sentence is written in, written by hand for this project.

`common/catalogue/README.md` details the catalogue's layout and the Ergopti
layout extension's own hotstrings.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:hotstring-catalogue-regressions
```

It types the shipped rules through the browser engine and checks the
catalogue's regression vectors; every driver suite also loads this
catalogue. `../tests/web/unit/catalog_package.test.js` checks what npm receives.

## How to add…

- A French or English hotstring: add it to the matching file of
  `languages/<language>/`, in its section.
- A hotstring valid in every language: add it to
  `common/catalogue/autocorrection.toml` or `common/catalogue/magickey.toml`.
- A language pack: create `languages/<language>/`, declare it in
  `common/catalogue/_index.toml`, and add its mount in manifest/paths.json.
