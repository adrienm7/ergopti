// tools/test/analyzer-formats/layout_formats.read_genkey.test.cjs

/**
 * ==============================================================================
 * MODULE: Reading a genkey Layout
 * DESCRIPTION:
 * What makes a text a genkey layout and what its keys and fingers give.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');

const F = load('layout_formats.js', 'LAYOUT_FORMATS');

const ROWS = ['q w e r t y u i o p', 'a s d f g h j k l ;', 'z x c v b n m , . /'];
const FINGERS = ['0 1 2 3 3 4 4 5 6 7', '0 1 2 3 3 4 4 5 6 7', '0 1 2 3 3 4 4 5 6 7'];
const text = (rows = ROWS, fingers = FINGERS, name = 'Gen') =>
	[name, ...rows, ...fingers].join('\n');
const bottom = (line) => text(ROWS, [FINGERS[0], FINGERS[1], line]);

module.exports = async () => {
	const read = F.fromGenkey(
		text(['Qx ~ * ß 1 y u i o p [ ] zz', ROWS[1], ROWS[2]], FINGERS, '  My Gen  ').replace(
			/\n/g,
			'\r\n'
		)
	);
	assert.equal(read.format, 'genkey');
	assert.equal(read.layout.name, 'My Gen');
	assert.equal(read.layout.id, 'my_gen');
	assert.equal(read.layout.fingering, 'standard');
	// The first character of each word, lower case, with its upper case on Shift.
	assert.deepStrictEqual(read.layout.rows.KeyQ, ['q', 'Q', null, null]);
	assert.equal(read.layout.rows.KeyW, undefined);
	assert.equal(read.layout.rows.KeyE, undefined);
	assert.deepStrictEqual(read.layout.rows.KeyR, ['ß', null, null, null]);
	assert.deepStrictEqual(read.layout.rows.KeyT, ['1', null, null, null]);
	assert.deepStrictEqual(read.layout.rows.Space, [' ', null, null, null]);
	assert.deepStrictEqual(read.unmapped, [{ what: 'key', detail: '0:12 (z)' }]);

	// The angle fingering is its first five bottom fingers.
	assert.equal(F.fromGenkey(bottom('1 2 3 3 3 4 4 5 6 7')).layout.fingering, 'angle');
	assert.equal(F.fromGenkey(bottom('1 2 3 3 3 9 9')).layout.fingering, 'angle');
	assert.equal(F.fromGenkey(bottom('1 2 3 3 4 4 4 5 6 7')).layout.fingering, 'standard');

	// Not a genkey layout: each of its parts is needed.
	assert.equal(F.detect(text()), 'genkey');
	const not = {
		short: text(ROWS, FINGERS.slice(0, 2)),
		unnamed: text(ROWS, FINGERS, '   '),
		emptyRow: text([ROWS[0], '  ', ROWS[2]]),
		longFinger: bottom('0 1 2 33'),
		tail: bottom('0 1 2 3a'),
		head: bottom('0 1 2 a3'),
		letters: text(ROWS, [FINGERS[0], 'a b', FINGERS[2]]),
		blankFingers: text(ROWS, [FINGERS[0], FINGERS[1], ' ']) + '\nx'
	};
	for (const [why, body] of Object.entries(not))
		assert.throws(() => F.fromGenkey(body), { code: 'format_invalid', detail: 'genkey' }, why);
};
