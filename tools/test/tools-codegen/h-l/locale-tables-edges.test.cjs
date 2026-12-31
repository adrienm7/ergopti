// tools/test/tools-codegen/h-l/locale-tables-edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Locale Table Codegen Edges
 * DESCRIPTION:
 * One locale alone out of step between the two shared files already stops the
 * run, and each written file is named from the repository root.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO_ROOT } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared, appPath } = require('../../../lib/paths.cjs');

const ORDER = shared('core', 'i18n', 'data', 'locale_order.json');
const NAMES = shared('core', 'i18n', 'data', 'locale_names.json');

function generate(order, locales, variants = {}) {
	return load('app/codegen-locale-tables.cjs', {
		files: { [ORDER]: JSON.stringify({ order }), [NAMES]: JSON.stringify({ locales, variants }) }
	});
}

const LOCALES = { fr: { name: 'Français', flag: 'f' }, ja: { name: '日本語', flag: 'j' } };

test('a single ordered locale without a name is refused', () => {
	const run = generate(['fr', 'ja', 'de'], LOCALES);
	assert.equal(run.exit, 1);
	assert.equal(run.writes.size, 0);
});

test('a single named locale outside the order is refused', () => {
	const run = generate(['fr'], LOCALES);
	assert.equal(run.exit, 1);
	assert.equal(run.writes.size, 0);
});

test('the written files are listed relative to the repository, with forward slashes', () => {
	const run = generate(['fr', 'ja'], LOCALES);
	const expected = [
		'macos/_generated/locale_table.lua',
		'linux/_generated/locale_table.lua',
		'macos/_generated/locale_variants.lua',
		'linux/_generated/locale_variants.lua',
		'windows/_generated/locale_table.ahk'
	].map((output) => {
		const file = appPath(output);
		return `  wrote ${path.relative(REPO_ROOT, file).split(path.sep).join('/')}`;
	});
	assert.deepEqual(run.logs.slice(0, 5), expected);
});

const CANADA = { of: 'fr', name: 'Français (Canada)', flag: 'c' };

test('a variant is written beside the interface languages, never among them', () => {
	const { writes, exit } = generate(['fr', 'ja'], LOCALES, { 'fr-CA': CANADA });
	assert.equal(exit, null);
	for (const os of ['macos', 'linux']) {
		assert.ok(
			writes
				.get(appPath(`${os}/_generated/locale_variants.lua`))
				.endsWith('\nreturn {\n\t{ code = "fr-CA", flag = "c", name = "Français (Canada)" },\n}\n')
		);
		assert.doesNotMatch(writes.get(appPath(`${os}/_generated/locale_table.lua`)), /fr-CA/);
	}
	const [languages, variants] = writes
		.get(appPath('windows/_generated/locale_table.ahk'))
		.split('LocaleVariantData() {');
	assert.doesNotMatch(languages, /fr-CA/);
	assert.match(variants, /\{ Code: "fr-CA", Tag: "\[FR-CA\]", Name: "Français \(Canada\)" \},/);
});

test('a variant without its language, its name, its flag or a code of its own is refused', () => {
	const broken = [
		{ 'fr-CA': { ...CANADA, of: 'de' } },
		{ 'fr-CA': { ...CANADA, name: '' } },
		{ 'fr-CA': { ...CANADA, flag: undefined } },
		{ ja: CANADA }
	];
	for (const variants of broken) {
		const run = generate(['fr', 'ja'], LOCALES, variants);
		assert.equal(run.exit, 1);
		assert.equal(run.writes.size, 0);
		assert.match(run.errors[0], new RegExp(`variant\\(s\\) ${Object.keys(variants)[0]} need`));
	}
});
