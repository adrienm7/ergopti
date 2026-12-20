<!-- packages/services/i18n/README.md -->

# @ergopti/i18n

Loads the user-facing strings of every locale with their fallback cascade,
for the three drivers and the WebView pages.

## Purpose

One locale catalogue and one resolution cascade serve the Windows, macOS
and Linux drivers and every WebView page of the app and the site: the active locale, then
English, then French, with the ★ placeholder replaced by the trigger
character the user chose.
Writing the strings themselves follows the i18n skill
(`.agents/skills/i18n/SKILL.md`): every key in all 21 locales, French
punctuation, product names through placeholders.

The drivers and pages still load these files from the app tree, under
`core/i18n/` of the shared and per-driver folders and as the shared UI's
`i18n.js`: each is a generated mount of this package (manifest/paths.json
`mounts`, restructure plan section 9.12). The mounted files are byte-identical,
so the Lua module names (`core.i18n.engine.core`), the AutoHotkey includes
and the page URLs are unchanged. Edit the files here, never a mount;
`npm run gen` and the pre-commit hook rewrite it.

## Public API

The public entry is `src/common/core.lua`, the shared cascade: the
fallback chain, the key lookup and the ★ substitution, with its JSON
decoder and file paths injected by each driver. `src/common/scope.lua` and `src/common/label_value.lua` are its
helpers. The macOS and Linux drivers wrap it in `src/<os>/locale.lua` and
`src/<os>/i18n.lua`; Windows reads the same locale files through its own
AutoHotkey loader, `src/windows/locale.ahk` and `src/windows/i18n.ahk`. `src/web/i18n.js` fills a page's
`data-i18n` elements from the seeded strings or the locale files.

## Data

`locales/<code>.json` holds every user-facing string, one flat key set per
locale, `en.json` the reference. `catalog/common/locale_order.json` lists
the locales in menu order and `catalog/common/locale_names.json` their
native names. The generators that project strings into the drivers (the
Linux shell messages, the window titles, the locale tables) read them here.

## Tests

Run the module's tests from the repository root:

```sh
npm run test:locale-resolution-single-source
```

The catalogue has `npm run test:locale-catalogue-complete` and
`npm run test:locale-order`, the WebView loader `npm run test:i18n-cascade`
and `npm run test:i18n-fallback-path`; the driver tests still live in each
driver's `tests/` folder. The Node tests need only Node on every platform.

## How to add…

- A string: add its key to `locales/en.json` and to every other locale
  file, then run `npm run gen`.
- A locale: add `locales/<code>.json` with the full key set, list it in
  `catalog/common/locale_order.json` and `catalog/common/locale_names.json`,
  then run `npm run gen`.
- A fallback rule: change `src/common/core.lua` and its cases in the
  drivers' i18n tests.
