// tools/test/analyzer-formats/layout_formats.read_xkb.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading an XKB File as the Other Readers Do
 * DESCRIPTION:
 * The analysis page's XKB reader against the two references it has: the
 * .keylayout an XKB file was written from (the shared conversion vectors and the
 * published Ergopti files) and libX11's Compose table.
 *
 * FEATURES & RATIONALE:
 * 1. A cell of the .keylayout that types one character, or nothing, reads the
 *    same from the XKB. Two kinds may differ, because an XKB symbols file
 *    writes a stand-in keysym its Compose file gives a meaning to: a cell of
 *    several characters and a dead key of the layout's own.
 * 2. What each standard dead key composes is X11's table, whole.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { load } = require('./load.cjs');
const { shared } = require('../../lib/paths.cjs');
const { abs } = require('../../lib/repo-paths.cjs');

const LAYERS = 4;
const LINUX_LAYOUTS = abs('layouts', 'catalog', 'platforms', 'linux');
const MACOS_BUNDLES = abs('layouts.macos_bundles');
const X11_ACCENTS = path.join(
	__dirname,
	'..',
	'fixtures',
	'layout-formats',
	'libx11',
	'accents.json'
);

const F = load('layout_formats.js', 'LAYOUT_FORMATS');
const DATA = load('_generated/analysis_data.js', 'LAYOUT_ANALYSIS_DATA');
const tools = {
	composer: load('../layout_composer/composer_model.js', 'LayoutComposer'),
	table: load('../layout_composer/_generated/composer_data.js', 'LAYOUT_COMPOSER_DATA'),
	analysis: load('analysis_engine.js', 'LAYOUT_ANALYSIS', { LAYOUT_ANALYSIS_DATA: DATA })
};

const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/** Whether a cell types one character. */
const single = (cell) => typeof cell === 'string' && Array.from(cell).length === 1;

/**
 * Compares an XKB file with the .keylayout it was written from.
 * @returns {number} The cells held equal.
 */
function sameCells(name, keylayout, xkb, convention) {
	const mac = F.fromKeylayout(keylayout, 'reference', convention, tools).layout.rows;
	const linux = F.fromXkb(xkb).layout.rows;
	let compared = 0;
	for (const code of new Set([...Object.keys(mac), ...Object.keys(linux)]))
		for (let layer = 0; layer < LAYERS; layer++) {
			const expected = (mac[code] || [])[layer] ?? null;
			const got = (linux[code] || [])[layer] ?? null;
			if (expected !== null && !single(expected)) continue;
			assert.equal(got, expected, `${name}: ${code}, layer ${layer}`);
			compared++;
		}
	return compared;
}

/** The shared conversion vectors. */
function conversionVectors() {
	const { vectors } = readJson(
		shared('tests', 'corpus', 'keylayout', 'xkb_conversion_vectors.json')
	);
	for (const vector of vectors)
		assert.ok(
			sameCells(vector.name, vector.keylayout, vector.symbols, vector.convention) > 0,
			vector.name
		);
}

/** Every published Ergopti file that has its .keylayout. */
function publishedFiles() {
	const keylayouts = new Map(
		fs
			.readdirSync(MACOS_BUNDLES, { recursive: true })
			.filter((file) => file.endsWith('.keylayout'))
			.map((file) => [path.basename(file, '.keylayout'), path.join(MACOS_BUNDLES, file)])
	);
	const files = fs
		.readdirSync(LINUX_LAYOUTS, { recursive: true })
		.filter((file) => file.endsWith('.xkb') && keylayouts.has(path.basename(file, '.xkb')));
	assert.ok(files.length > 0, 'no published XKB file has its .keylayout');
	for (const file of files) {
		const id = path.basename(file, '.xkb');
		sameCells(
			id,
			fs.readFileSync(keylayouts.get(id), 'utf8'),
			fs.readFileSync(path.join(LINUX_LAYOUTS, file), 'utf8'),
			'iso'
		);
	}
}

/** A key type gives the levels their order: the key's own type, then its block's. */
function levelOrder() {
	const cells = (extra, body) =>
		F.fromXkb(`xkb_symbols "a" {\n${extra} key <AC01> { ${body} };\n};`).layout.rows.KeyA;
	const seven = 'type[group1] = "ERGOPTI_SEVEN_LEVEL"';
	assert.deepEqual(cells('', `${seven}, [ a, b, c, d, e, f, g ]`), ['a', 'c', 'f', 'g']);
	assert.deepEqual(cells(` key.${seven};\n`, '[ a, b, c, d, e, f, g ]'), ['a', 'c', 'f', 'g']);
	assert.deepEqual(
		cells(` key.${seven};\n`, 'type[group1] = "FOUR_LEVEL", [ a, b, c, d ]'),
		['a', 'b', 'c', 'd'],
		"the key's own type wins"
	);
	assert.deepEqual(cells('', `${seven}, [ a, b, c ]`), ['a', 'c', null, null]);
}

/** Each standard dead key types what X11's Compose table says, and only that. */
function x11Accents() {
	const { accents } = readJson(X11_ACCENTS);
	assert.deepEqual(Object.keys(accents).sort(), Object.keys(F.ACCENTS).sort());
	const keysym = (char) => `U${char.codePointAt(0).toString(16).toUpperCase().padStart(4, '0')}`;
	for (const [accent, table] of Object.entries(accents))
		for (const [char, result] of Object.entries(table)) {
			const { dead } = F.fromXkb(
				`xkb_symbols "a" {\n key <AC01> { [ ${keysym(char)}, dead_${accent} ] };\n};`
			).layout;
			assert.equal(dead[accent][char], result, `dead_${accent} then ${char}`);
		}
}

module.exports = async () => {
	conversionVectors();
	publishedFiles();
	levelOrder();
	x11Accents();
};
