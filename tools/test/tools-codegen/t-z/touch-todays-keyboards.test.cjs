// tools/test/tools-codegen/t-z/touch-todays-keyboards.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboards Of Today Behavior
 * DESCRIPTION:
 * todays-keyboards.cjs reads a layout and the rows of the phone, and tells where
 * each character is on a screen. The layout and the rows are small ones written
 * here, so that each place is worked out by hand.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const model = require('../../../codegen/touch-keyboard/thumb-model.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');

const LAYOUTS = repoPaths.abs('analyzer', '_generated', 'analysis_data.js');
const SHAPES = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'shapes.json'
);
/** A row of twelve keys, one of two and one of one. */
const TOP = ['Q', 'W', 'E', 'R', 'T', 'Y', 'U', 'I', 'O', 'P', 'Left', 'Right', 'Far'];
const rows = {
	...Object.fromEntries([...'azertyuiop'].map((letter, i) => [TOP[i], [letter]])),
	// After ten keys, a sign is left out and a letter is not.
	Left: ['$'],
	Right: ['é'],
	Far: ['ab'],
	A: ['’'],
	S: [null],
	D: ['l'],
	Z: [',']
};
const files = {
	[LAYOUTS]: `const LAYOUT_ANALYSIS_DATA = ${JSON.stringify({
		layouts: [
			{ id: 'other', rows: {} },
			{ id: 'small', rows }
		]
	})};`,
	[SHAPES]: JSON.stringify({
		rows: { upper: TOP, home: ['A', 'S', 'Missing', 'D'], lower: ['Z'] }
	})
};
const boards = (CHARACTERS) =>
	load('touch-keyboard/todays-keyboards.cjs', {
		files,
		modules: { './board-designs.cjs': { CHARACTERS } }
	}).exports;

const near = (value, expected, message) =>
	assert.ok(Math.abs(value - expected) < 1e-9, `${message}: ${value} for ${expected}`);

test('a key is as wide as the letters of its row allow, 54 dp high, held for 320 ms', () => {
	const { HOLD, TODAY_ROW } = boards([]);
	assert.deepEqual([TODAY_ROW, HOLD], [54, 320]);
});

test('each row has its first ten keys, then its letters alone, without the holes', () => {
	const keys = boards([]).today('small');
	assert.deepEqual(
		keys.filter(({ y }) => y === 0).map(({ character, x }) => character + x),
		['a0', 'z1', 'e2', 'r3', 't4', 'y5', 'u6', 'i7', 'o8', 'p9', 'é10']
	);
	assert.deepEqual(
		keys.filter(({ y }) => y > 0),
		[
			{ character: "'", x: 0, y: 1 },
			{ character: 'l', x: 1, y: 1 },
			{ character: ',', x: 0, y: 2 }
		]
	);
});

test('one thumb takes every key, by the place it is at', () => {
	const { places, spaces } = boards([]).todaySlots('small', 1, 440);
	// Eleven columns of 40 dp, in rows of 54.
	const [column, row] = [40 * 0.15875, 54 * 0.15875];
	const e = places.get('e');
	near(e.x, 2.5 * column, 'x');
	near(e.y, 0.5 * row, 'y');
	assert.deepEqual([e.width, e.direction, e.left], [column, null, false]);
	near(e.reach, model.reach(2.5 / 11, 0.5 / 4), 'reach');
	near(places.get('l').reach, model.reach(1.5 / 11, 1.5 / 4), 'reach');
	assert.equal(spaces.length, 1);
	near(spaces[0].x, 5.5 * column, 'the space bar is in the middle');
	near(spaces[0].y, 3.5 * row, 'under the three rows');
	near(spaces[0].reach, model.reach(0.5, 3.5 / 4), 'reach');
	assert.equal(spaces[0].left, false);
	// On a wide screen, the height of a key is its smaller side.
	near(boards([]).todaySlots('small', 1, 1100).places.get('e').width, row, 'width');
});

test('two thumbs share the keys after the fifth column, and both reach the space bar', () => {
	const { places, spaces } = boards([]).todaySlots('small', 2, 440);
	assert.deepEqual(
		['a', 't', 'y', 'é'].map((character) => places.get(character).left),
		[true, true, false, false]
	);
	for (const slot of [...places.values(), ...spaces]) assert.equal(slot.reach, 1);
	assert.deepEqual(
		spaces.map(({ left }) => left),
		[true, false]
	);
	assert.equal(spaces[0].x, spaces[1].x);
});

test('what no key shows is held for on its letter, or on the « l », then slid to', () => {
	const { places } = boards(['e', 'è', '?']).todaySlots('small', 2, 440);
	const { extra, ...base } = places.get('è');
	assert.deepEqual(base, places.get('e'));
	near(extra, 320 + model.slideTime(1, true), 'the left thumb');
	assert.equal(places.get('e').extra, undefined);
	const { extra: other, ...sign } = places.get('?');
	assert.deepEqual(sign, places.get('l'));
	near(other, 320 + model.slideTime(1, true), 'the left thumb');
	const right = boards(['ù']).todaySlots('small', 2, 440).places.get('ù');
	near(right.extra, 320 + model.slideTime(1, false), 'the right thumb');
});
