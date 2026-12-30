// tools/test/test-wrap-symbol-i18n.cjs

/**
 * ==============================================================================
 * MODULE: Wrap Symbol Locale Gate
 * DESCRIPTION:
 * Checks the localized text of the « Sélection + symbole » feature: every group
 * of the shared catalogue names a label every locale translates, the custom
 * section has its title, every add row uses the « ⊕ … » style, and the French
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
// The add rows that read « [+ … ] » until the maintainer chose « ⊕ … » (2026-12-20).
const ADD_KEYS = [
	'menu.shortcuts.wrap_symbols_add_custom',
	'menu.shortcuts.alt_add',
	'menu.shortcuts.ctrl_add',
	'menu.shortcuts.cmd_add',
	'menu.shortcuts.ctrl_shift_add',
	'menu.shortcuts.cmd_shift_add',
	'menu.shortcuts.cmd_ctrl_add',
	'menu.shortcuts.win_add',
	'menu.shortcuts.super_add'
];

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
	check(
		typeof strings['menu.shortcuts.wrap_symbols_custom_header'] === 'string' &&
			strings['menu.shortcuts.wrap_symbols_custom_header'].trim() !== '',
		`${locale}.json has no custom-symbols section title`
	);
	for (const [key, value] of Object.entries(strings)) {
		// Every add row reads « ⊕ Ajouter … », like the ↺ and ✕ prefixes.
		check(
			!/^\[\+ .*\]$/.test(value),
			`${locale}.json ${key} keeps the old [+ …] add style: ${value}`
		);
		if (ADD_KEYS.includes(key))
			check(value.startsWith('⊕ '), `${locale}.json ${key} has no ⊕ prefix`);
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
