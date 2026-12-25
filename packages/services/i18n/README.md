<!-- packages/services/i18n/README.md -->

# @ergopti/i18n

The interface strings of a keyboard app in 21 languages, ready for a tool or a port of your own.

Keys, layers, shortcuts, tap-holds, settings, typing statistics: over 8,000 strings, each in every language. A string
missing in one language comes in English, then in French, so nothing is ever blank. The names of the products are
yours to give.

It runs in Node, reads a language only when it is asked for, and has no dependency.

```sh
npm install @ergopti/i18n
```

<!-- example -->

```js
import { createTranslator, listLocales } from '@ergopti/i18n';

const locales = listLocales();
console.log(
	locales.length,
	locales
		.map(({ code }) => code)
		.slice(0, 5)
		.join(' ')
);

for (const code of ['en', 'fr', 'de', 'ja']) {
	const { get } = createTranslator(code, { names: { app: 'My app' } });
	console.log(`${get('button.cancel')} | ${get('accessibility.tray_tip_paused')}`);
}
```

It prints:

```text
21 da de en es fr
Cancel | My app (paused)
Annuler | My app (en pause)
Abbrechen | My app (pausiert)
キャンセル | My app（一時停止中）
```

The 0.x versions may still change their API; the [changelog](CHANGELOG.md) says how. The package comes from
[Ergopti](https://github.com/adrienm7/ergopti), an ergonomic layout and its apps.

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

npm receives `src/node/index.js` (`listLocales`, `createTranslator`), the
same cascade in JavaScript for a tool outside the app, with the locale files.

## Data

`locales/<code>.json` holds every user-facing string, one flat key set per
locale, `en.json` the reference. `catalog/common/locale_order.json` lists
the locales in menu order and `catalog/common/locale_names.json` their
native names. The generators that project strings into the drivers (the
Linux shell messages, the window titles, the locale tables) read them here.

## Words settled from the systems' own texts

The short words of a drawn key (`layer_short.*`) follow what macOS and Windows
already say to the reader. Two pages, opened in each language, are the source:
Apple's "Mac keyboard shortcuts" (`support.apple.com/<locale>/102650`) and
Microsoft's "Keyboard shortcuts in Word". The word both use wins. Read on
2026-12-23:

- German, select to an end: both say "bis zum Anfang / Ende der Zeile", so
  "Ausw. bis Zeil.-Anf."; "Zeile ausw." would mean the whole line. Both use
  "auswählen".
- Danish and Norwegian, select: "Marker" and "Merk", Microsoft's verbs. Apple
  says "Vælg" in Danish, but both call selected text "markeret"; its Norwegian
  "Marker" is the same word as "Merk", longer.
- Danish and Norwegian, delete forward: Apple's key names "Slet frem" and
  "Slett framover". Apple calls Backspace "Slet" / "Slett", so that word alone
  names the wrong key there.
- Czech arrows: "Doleva / Doprava", Apple's "Šipka doleva". Microsoft writes
  "šipka vlevo", yet "Nahoru / Dolů" beside them are directions too.
- Turkish, select to an end: Microsoft's "satırın başına kadar seç" is too long
  for a key, so "Satırda başa seç" says the same in fewer letters.
- Russian and Ukrainian, select: the whole verb, "Выделить" and "Виділити",
  from the "выделение" and "виділення" of Microsoft's page. It fits a key, and
  "Выд." is no usual abbreviation.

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
