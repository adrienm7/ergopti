// tools/test/tools-codegen/a-g/chords.test.cjs

/**
 * ==============================================================================
 * MODULE: Chords Of Eight Fingers Tests
 * DESCRIPTION:
 * The order in which chords.cjs gives the chords: one finger, then two of both
 * hands, then two neighbors, then two apart or three in a row.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { tool } = require('../helpers/touch-boards.cjs');

const { table } = tool('chords.cjs');

const ORDER = (
	'4 5 3 6 2 7 1 8 45 35 46 36 25 34 47 56 26 37 15 23 27 48 67 16 38 17 28 12 78 18 24 57 14 58 ' +
	'234 567 13 68 123 678'
).split(' ');

test('the chords come from the easiest to the hardest', () => {
	const characters = ORDER.map((_, i) => `c${i}`);
	assert.deepEqual(
		table(characters),
		ORDER.map((fingers, i) => ({ text: `c${i}`, fingers }))
	);
});

test('a board with more characters than the hands have chords is refused', () => {
	assert.throws(() => table([...ORDER, 'one more']), /more characters than chords/);
});
