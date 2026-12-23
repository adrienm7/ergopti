<!-- packages/features/hotstrings/catalog/README.md -->

# @ergopti/hotstrings-catalog

The hotstring catalogue every Ergopti engine loads: the shared rules, the
French and English packs, their categories, priorities and defaults, and the
personal-info fields.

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

## Data

- `common/catalogue/`: the rules valid in every language (`autocorrection.toml`,
  `magickey.toml`), the category order and packs (`_index.toml`), the delay
  and colour defaults (`defaults.toml`), the collision priority tiers
  (`priority.json`, `collision_allowlist.json`), the personal-file policy
  (`personal_files.json`) and the schema of every TOML file (`schema.md`).
- `languages/french/`, `languages/english/`: each pack's `autocorrection.toml`
  and `magickey.toml`.
- The English section `misspellings` was written for this project, so it has no
  licence of its own. The large Debian word lists, Lexique and Norvig's web word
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
catalogue.

## How to add…

- A French or English hotstring: add it to the matching file of
  `languages/<language>/`, in its section.
- A hotstring valid in every language: add it to
  `common/catalogue/autocorrection.toml` or `common/catalogue/magickey.toml`.
- A language pack: create `languages/<language>/`, declare it in
  `common/catalogue/_index.toml`, and add its mount in manifest/paths.json.
