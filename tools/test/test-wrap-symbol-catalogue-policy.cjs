// tools/test/test-wrap-symbol-catalogue-policy.cjs

/**
 * ==============================================================================
 * MODULE: Wrap Symbol Catalogue Policy Gate
 * DESCRIPTION:
 * Pins the content policy of the shared wrap-selection catalogue
 * (_shared/keyboard/data/wrap_symbols/wrap_symbols.json), which every driver
 * renders and wraps with:
 *   1. « Emphase Markdown » holds only the real emphasis markers * _ ~.
 *   2. « Tirets » holds the hyphen-minus and the Unicode dashes.
 *   3. Every printable ASCII punctuation character has a pair.
 *   4. Only the characters usually typed to REPLACE a selection (the dashes,
 *      the full stop, the comma) are shipped off by default.
 *   5. A dash is labelled with its code point: the dashes look alike, and a
 *      row titled "-" alone is a separator for the shared menu renderer.
 *
 * WHY:
 * The Markdown group used to hold | / \, the hyphen and the full stop were
 * missing, and every new pair is on by default, which would turn a dash typed
 * over a selection into a wrap (wrap-default-off-2026-12-20).
 * ==============================================================================
 */

'use strict';

const fs = require('fs');

const paths = require('#paths');

const CATALOGUE = paths.abs(
	'ergoptia.shared',
	'keyboard',
	'data',
	'wrap_symbols',
	'wrap_symbols.json'
);

const errors = [];
let checks = 0;
const check = (ok, message) => {
	checks += 1;
	if (!ok) errors.push(message);
};
const same = (actual, expected, message) =>
	check(
		JSON.stringify(actual) === JSON.stringify(expected),
		`${message}: expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`
	);

const DASHES = ['-', '\u2212', '\u2013', '\u2014', '\u2012', '\u2015', '\u2011', '\u2010'];
const DEFAULT_OFF = [...DASHES, '.', ','];

const catalogue = JSON.parse(fs.readFileSync(CATALOGUE, 'utf8'));
const groups = new Map(catalogue.groups.map((group) => [group.i18n, group.pairs]));
const pairs = catalogue.groups.flatMap((group) => group.pairs);
const lefts = (key) => (groups.get(key) || []).map((pair) => pair.left);

same(lefts('menu.shortcuts.wrap_group_markdown'), ['*', '_', '~'], 'Markdown emphasis group');
same(lefts('menu.shortcuts.wrap_group_dashes'), DASHES, 'dashes group');
for (const symbol of ['|', '/', '\\', '^', '\u00b0', '.', ',', '%']) {
	check(
		lefts('menu.shortcuts.wrap_group_other').includes(symbol),
		`« Autres symboles » lacks ${symbol}`
	);
}

const trimmed = new Set(pairs.flatMap((pair) => [pair.left.trim(), pair.right.trim()]));
for (let code = 0x21; code <= 0x7e; code += 1) {
	const symbol = String.fromCharCode(code);
	if (/[A-Za-z0-9]/.test(symbol)) continue;
	check(trimmed.has(symbol), `no catalogue pair wraps with the ASCII punctuation ${symbol}`);
}

const seen = new Set();
for (const pair of pairs) {
	check(!seen.has(pair.left), `the opening symbol ${pair.left} is listed twice`);
	seen.add(pair.left);
	const flag = pair.enabled_by_default;
	check(
		flag === undefined || flag === false,
		`${pair.left}: enabled_by_default is either absent (on) or false`
	);
	same(
		flag === false,
		DEFAULT_OFF.includes(pair.left),
		`${pair.left} default posture (off only for the characters typed to replace a selection)`
	);
	const codepoint = pair.show_codepoint === true;
	check(
		pair.show_codepoint === undefined || codepoint,
		`${pair.left}: show_codepoint is absent or true`
	);
	same(codepoint, DASHES.includes(pair.left), `${pair.left} code point label`);
	check(
		codepoint || pair.left.trim() !== '-',
		'a pair labelled "-" alone would render as a separator'
	);
}

if (errors.length > 0) {
	console.error(`FAIL: ${errors.length} wrap catalogue policy problem(s):`);
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}
console.log(`OK: wrap catalogue policy (${checks} checks).`);
