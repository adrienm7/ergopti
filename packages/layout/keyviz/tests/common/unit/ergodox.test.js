// packages/layout/keyviz/tests/common/unit/ergodox.test.js

/**
 * The ErgoDox is the one QMK publishes
 * (https://github.com/qmk/qmk_firmware/blob/master/keyboards/ergodox_ez/base/keyboard.json,
 * LAYOUT_ergodox): each column's height, the tall inner keys of one unit, and
 * two halves that mirror each other. It drew the inner keys 1.5 units wide and
 * left the last key of the right half apart from the others (2026-12-23).
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getGeometry } from '../../../src/common/index.js';

// Each column of the left half: its x, its width, and the y and height of its keys.
const LEFT = [
	{ x: 0, w: 1.5, keys: [0.375, 1.375, 2.375, 3.375] },
	{ x: 1.5, w: 1, keys: [0.375, 1.375, 2.375, 3.375, 4.375] },
	{ x: 2.5, w: 1, keys: [0.125, 1.125, 2.125, 3.125, 4.125] },
	{ x: 3.5, w: 1, keys: [0, 1, 2, 3, 4] },
	{ x: 4.5, w: 1, keys: [0.125, 1.125, 2.125, 3.125, 4.125] },
	{ x: 5.5, w: 1, keys: [0.25, 1.25, 2.25, 3.25] },
	{ x: 6.5, w: 1, keys: [0.25, [1.25, 1.5], [2.75, 1.5]] }
];
const OUTER = { x: 0.5, y: 4.375 };

const place = (key) => [key.x, key.y, key.w ?? 1, key.h ?? 1].join(' ');

test('the left half has its published columns', () => {
	const expected = LEFT.flatMap(({ x, w, keys }) =>
		keys.map((entry) => {
			const [y, h] = Array.isArray(entry) ? entry : [entry, 1];
			return place({ x, y, w, h });
		})
	).concat(place(OUTER));
	const drawn = getGeometry('ergodox').keys.filter((key) => key.hand === 'left' && !key.r);
	assert.deepEqual(drawn.map(place).sort(), expected.sort());
});

test('the right half mirrors the left one, thumbs included', () => {
	const { keys } = getGeometry('ergodox');
	const width = Math.max(...keys.filter((key) => !key.r).map((key) => key.x + (key.w ?? 1)));
	const mirrored = (key) =>
		[width - key.x - (key.w ?? 1), key.y, key.w ?? 1, key.h ?? 1, -(key.r ?? 0) || 0].join(' ');
	const own = (key) => [key.x, key.y, key.w ?? 1, key.h ?? 1, key.r ?? 0].join(' ');
	const half = (hand) => keys.filter((key) => key.hand === hand);
	assert.deepEqual(half('left').map(mirrored).sort(), half('right').map(own).sort());
	for (const key of half('right').filter((entry) => entry.r))
		assert.equal(width - key.rx, half('left').find((entry) => entry.r).rx);
});
