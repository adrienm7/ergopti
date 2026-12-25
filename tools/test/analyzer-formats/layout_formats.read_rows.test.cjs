// tools/test/analyzer-formats/layout_formats.read_rows.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading Rows of Characters
 * DESCRIPTION:
 * What plain rows and a cmini JSON put on each key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

const keys = (result) => result.layout.rows;
const chars = (result, codes) => codes.map((code) => keys(result)[code]?.[0]);
const BLOCK = 'qwertyuiop\nasdfghjkl;\nzxcvbnm,./';
const THIRTY = BLOCK.replace(/\n/g, '');

/** Three rows, on separate lines or one. */
function assertThreeRows() {
	// Three rows, Windows line ends and blank lines included.
	const block = F.fromRows('\r\nqwertyuiop\r\n   \r\nasdfghjkl;\r\nzxcvbnm,./\r\n', 'My Keys');
	assert.equal(block.format, 'rows');
	assert.equal(block.layout.id, 'my_keys');
	assert.equal(block.layout.name, 'My Keys');
	assert.equal(block.layout.fingering, 'standard');
	assert.deepStrictEqual(block.unmapped, []);
	assert.deepStrictEqual(keys(block).KeyQ, ['q', 'Q', null, null]);
	assert.deepStrictEqual(keys(block).Semicolon, [';', null, null, null]);
	assert.deepStrictEqual(keys(block).Space, [' ', null, null, null]);
	assert.equal(keys(block).Slash[0], '/');
	assert.equal(F.fromRows(BLOCK).layout.name, 'Layout');

	// Exactly 30 keys on one line are the three rows, spaced or not.
	for (const line of [THIRTY, Array.from(THIRTY).join(' ')])
		assert.deepStrictEqual(chars(F.fromRows(line), ['KeyP', 'KeyA', 'KeyZ']), ['p', 'a', 'z']);
	// Any other count is one row, its keys past the row reported by place.
	for (const extra of [THIRTY.slice(0, 29), `${THIRTY}é`]) {
		const one = F.fromRows(extra);
		assert.equal(keys(one).KeyA, undefined, extra);
		assert.deepStrictEqual(one.unmapped[0], { what: 'key', detail: '0:12' });
	}
	// Two lines holding 30 keys stay two rows.
	const two = F.fromRows(`${THIRTY.slice(0, 12)}\n${THIRTY.slice(12, 30)}`);
	assert.equal(keys(two).KeyA[0], THIRTY[12]);
	assert.equal(keys(two).KeyZ, undefined);
}

/** Spaced rows, extra rows and duplicates. */
function assertSpacedRows() {
	// Spaced rows take a word per key; « ~ » and « * » leave a key empty.
	const spaced = F.fromRows(' th ~  * ß 1 \nb');
	assert.deepStrictEqual(keys(spaced).KeyQ, ['th', null, null, null]);
	assert.equal(keys(spaced).KeyW, undefined);
	assert.equal(keys(spaced).KeyE, undefined);
	assert.deepStrictEqual(keys(spaced).KeyR, ['ß', null, null, null]);
	assert.deepStrictEqual(keys(spaced).KeyT, ['1', null, null, null]);

	// Rows past the third are reported whole.
	assert.deepStrictEqual(F.fromRows(`${BLOCK}\n  1 2 \n34`).unmapped, [
		{ what: 'key', detail: '3:* (1 2)' },
		{ what: 'key', detail: '4:* (34)' }
	]);

	// A character on two keys names both places, counted from one.
	assert.throws(() => F.fromRows('ab\ncdb'), {
		code: 'format_duplicate',
		values: { char: 'b', row1: 1, column1: 2, row2: 2, column2: 3 }
	});
}

/** A cmini document and what is refused. */
function assertCmini() {
	// cmini: keys by place; its thumb row has no key here.
	const cmini = F.fromRows(
		{
			name: 'Mini',
			board: 'angle',
			keys: {
				a: { row: 0, col: 0 },
				b: { row: 2, col: 9 },
				'': { row: 1, col: 0 },
				e: { row: 3, col: 4 }
			}
		},
		'file'
	);
	assert.equal(cmini.format, 'cmini');
	assert.equal(cmini.layout.name, 'Mini');
	assert.equal(cmini.layout.fingering, 'angle');
	assert.deepStrictEqual(keys(cmini), {
		KeyQ: ['a', 'A', null, null],
		Slash: ['b', 'B', null, null],
		Space: [' ', null, null, null]
	});
	assert.deepStrictEqual(cmini.unmapped, [{ what: 'key', detail: '3:4 (e)' }]);
	for (const name of ['', 7, undefined])
		assert.equal(F.fromRows({ name, keys: {} }, 'file').layout.name, 'file', String(name));

	for (const pos of [
		null,
		5,
		{ row: 0.5, col: 0 },
		{ row: 0, col: '1' },
		{ row: -1, col: 0 },
		{ row: 0, col: -1 }
	])
		assert.throws(
			() => F.fromRows({ keys: { a: pos } }),
			{ code: 'format_invalid', detail: 'keys a' },
			JSON.stringify(pos)
		);

	// Neither text nor a cmini or DOF document.
	for (const input of [null, undefined, {}, { keys: [] }, 5])
		assert.throws(() => F.fromRows(input), { code: 'format_invalid', detail: 'rows' });
	assert.equal(F.fromRows({ layers: { main: ['a'] }, board: 'ortho' }).format, 'dof');
}

/** Empty keys, tabs and indented rows. */
function assertBlanks() {
	// An empty cmini key stays empty, whatever the others hold.
	const lone = F.fromRows({ keys: { b: { row: 2, col: 9 } } });
	assert.deepStrictEqual(Object.keys(keys(lone)).sort(), ['Slash', 'Space']);
	// Tabs around an unspaced row are not keys.
	assert.deepStrictEqual(chars(F.fromRows('\tqw\t\nas'), ['KeyQ', 'KeyW', 'KeyE']), [
		'q',
		'w',
		undefined
	]);

	// An indented row is one key per character, and tabs separate keys as spaces do.
	const indented = F.fromRows('qwertyuiop\n  asdfghjkl\nzxcvbnm');
	assert.deepStrictEqual(chars(indented, ['KeyA', 'KeyS', 'KeyL']), ['a', 's', 'l']);
	const tabbed = F.fromRows('q\tw\te\nasd\nzxc');
	assert.deepStrictEqual(chars(tabbed, ['KeyQ', 'KeyW', 'KeyE']), ['q', 'w', 'e']);
}

module.exports = async () => {
	assertThreeRows();
	assertSpacedRows();
	assertCmini();
	assertBlanks();
};
