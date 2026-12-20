// tools/test/test-wrap-symbol-i18n.cjs

/**
 * ==============================================================================
 * MODULE: Wrap Symbol Locale Gate
 * DESCRIPTION:
 * Checks the localized text of the « Sélection + symbole » feature: every group
 * of the shared catalogue names a label every locale translates, and the French
 * wrap strings use the typographic apostrophe the locale style requires.
 *
 * WHY:
 * The French dialog title shipped as « symbole d'encadrement » with a straight
 * apostrophe (wrap-i18n-apostrophe-2026-12-20), and a catalogue group whose key
 * a locale lacks renders its raw key in that language's menu.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const paths = require('#paths');

const LOCALES = paths.abs('i18n.package', 'locales');
const CATALOGUE = paths.abs(
	'ergoptia.shared',
	'keyboard',
	'data',
	'wrap_symbols',
	'wrap_symbols.json'
);
const WRAP_KEY = /^(menu|dialog)\.shortcuts\.wrap_/;

const errors = [];
let checks = 0;
const check = (ok, message) => {
	checks += 1;
	if (!ok) errors.push(message);
};

const locales = fs
	.readdirSync(LOCALES)
	.filter((name) => name.endsWith('.json'))
	.map((name) => name.slice(0, -5));
check(locales.length === 21, `expected 21 locales, found ${locales.length}`);

const catalogue = JSON.parse(fs.readFileSync(CATALOGUE, 'utf8'));
const groupKeys = catalogue.groups.map((group) => group.i18n);

for (const locale of locales) {
	const strings = JSON.parse(fs.readFileSync(path.join(LOCALES, `${locale}.json`), 'utf8'));
	for (const key of groupKeys) {
		check(
			typeof strings[key] === 'string' && strings[key].trim() !== '',
			`${locale}.json does not translate the catalogue group ${key}`
		);
	}
	if (locale !== 'fr') continue;
	for (const [key, value] of Object.entries(strings)) {
		if (!WRAP_KEY.test(key)) continue;
		check(!value.includes("'"), `fr.json ${key} uses a straight apostrophe: ${value}`);
	}
}

if (errors.length > 0) {
	console.error(`FAIL: ${errors.length} wrap-symbol locale problem(s):`);
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}
console.log(`OK: wrap-symbol locale gate (${checks} checks).`);
