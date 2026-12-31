// tools/test/tools-codegen/m-s/native-theme.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Theme Generator Behaviour
 * DESCRIPTION:
 * One palette feeds the three drivers, so colours must be resolved and
 * lowercased, order kept, and a malformed colour or unknown label refused. The
 * generator writes on load, so it runs as a copy in a temp tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { SHARED_REL, TREES_REL } = require('../../../lib/paths.cjs');
const { makeTree, loadLua } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/app/codegen-native-theme.cjs`;
const UI = `${SHARED_REL}/core/ui`;
const SOURCE = `${UI}/data/native_theme.toml`;
const TOOLTIP = `${UI}/data/tooltip/constants.toml`;
const LOCALE = `${SHARED_REL}/core/i18n/data/locales/en.json`;
const LUA = `${UI}/_generated/native_theme_data.lua`;
const AHK = `${TREES_REL}/windows/_generated/native_theme.ahk`;

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const THEME = `[[hotstring_palette]]
name = "red"
i18n = "colour.red"
hex = "#AA0000"

[[hotstring_palette]]
name = "accent"
i18n = "colour.accent"
hex_from = "personal"

[download_accent]
model = "#00ff00"
update = "#0000FF"
`;

function project(t, { theme = THEME, accent = '#ABCDEF' } = {}) {
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			`${repoPath('{tools.lib}')}/product/products.cjs`,
			'manifest/paths.json',
			'manifest/products.json'
		],
		files: {
			[SOURCE]: theme,
			[TOOLTIP]: `[accent_colors]\npersonal = "${accent}"\n`,
			[LOCALE]: { 'colour.red': 'Red', 'colour.accent': 'Accent' },
			[LUA]: 'untouched',
			[AHK]: 'untouched'
		}
	});
}

// =================================
// =================================
// ======= 2/ Projections ==========
// =================================
// =================================

test('the Lua module holds the ordered lowercase palette and accents', (t) => {
	const tree = project(t);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.match(run.stdout, /\[OK\] Generated the shared native theme data\./);
	assert.deepEqual(loadLua(tree.read(LUA)), {
		hotstring_palette: [
			{ name: 'red', i18n: 'colour.red', hex: '#aa0000' },
			{ name: 'accent', i18n: 'colour.accent', hex: '#abcdef' }
		],
		download_accent: { model: '#00ff00', update: '#0000FF' }
	});
});

test('the AHK palette is a BOM-prefixed function returning the same rows in order', (t) => {
	const tree = project(t);
	assert.equal(tree.run(SCRIPT).status, 0);
	const ahk = tree.read(AHK);
	assert.ok(ahk.startsWith('\ufeff; _generated/native_theme.ahk\n'));
	assert.equal(
		ahk.slice(ahk.indexOf('NativeThemeHotstringPalette() {')),
		'NativeThemeHotstringPalette() {\n\treturn [\n' +
			'\t\tMap("Name", "red", "I18n", "colour.red", "Hex", "#aa0000"),\n' +
			'\t\tMap("Name", "accent", "I18n", "colour.accent", "Hex", "#abcdef"),\n' +
			'\t]\n}\n'
	);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('a malformed theme reaches no driver', (t) => {
	const swap = (from, to) => ({ theme: THEME.replace(from, to) });
	const cases = [
		[{ theme: '[download_accent]\nmodel = "#000000"\n' }, /must list at least one color/],
		[
			{ theme: 'hotstring_palette = []\n[download_accent]\nm = "#000000"\n' },
			/must list at least one color/
		],
		[swap('hex = "#AA0000"\n', ''), /"red" needs exactly one of hex and hex_from/],
		[swap('hex = "#AA0000"', 'hex = "#AA0000"\nhex_from = "personal"'), /"red" needs exactly one/],
		[swap('#AA0000', '#AA000'), /"red" has hex "#AA000"/],
		[swap('#AA0000', '#AA00000'), /"red" has hex/],
		[swap('#AA0000', 'x#AA0000'), /"red" has hex/],
		[swap('#AA0000', '#GG0000'), /"red" has hex/],
		[swap('"#AA0000"', '5'), /"red" has hex "5"/],
		[swap('hex_from = "personal"', 'hex_from = "none"'), /"accent" has hex "undefined"/],
		[{ accent: 'blue' }, /"accent" has hex "blue"/],
		[swap('name = "accent"', 'name = "red"'), /duplicate colour "red"/],
		[swap('i18n = "colour.red"', 'i18n = "colour.blue"'), /unknown locale key "colour\.blue"/],
		[{ theme: THEME.slice(0, THEME.indexOf('[download_accent]')) }, /\[download_accent\] is empty/],
		[{ theme: `${THEME.slice(0, THEME.indexOf('model ='))}` }, /\[download_accent\] is empty/],
		[swap('#00ff00', 'green'), /download accent "model" has hex "green"/]
	];
	for (const [fixtures, message] of cases) {
		const tree = project(t, fixtures);
		const run = tree.run(SCRIPT);
		assert.notEqual(run.status, 0, String(message));
		assert.match(run.stderr, message);
		assert.equal(tree.read(LUA), 'untouched');
		assert.equal(tree.read(AHK), 'untouched');
	}
});
