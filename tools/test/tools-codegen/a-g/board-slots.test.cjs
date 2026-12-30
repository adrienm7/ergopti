// tools/test/tools-codegen/a-g/board-slots.test.cjs

/**
 * ==============================================================================
 * MODULE: Slots Of A Board Tests
 * DESCRIPTION:
 * Where board-slots.cjs puts the touches and the slides of small boards whose
 * millimeters are counted by hand, one inch being 160 dp.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { tool } = require('../helpers/touch-boards.cjs');

const { size, slotsOf } = tool('board-slots.cjs');
const { reach } = tool('thumb-model.cjs');

const MM = 25.4 / 160;
const key = (x, y, w = 1, h = 1) => ({ x, y, w, h });
const near = (found, expected, what) =>
	assert.ok(Math.abs(found - expected) < 1e-9, `${what}: ${found}, not ${expected}`);

/** Compares a slot with its place in dp. */
function at(slot, { x, y, width, reach: far, ...rest }) {
	near(slot.x, x * MM, 'x');
	near(slot.y, y * MM, 'y');
	near(slot.width, width * MM, 'width');
	near(slot.reach, far, 'reach');
	for (const [name, value] of Object.entries(rest)) assert.equal(slot[name], value, name);
}

const ONE = {
	columns: 4,
	rows: 3,
	row: 64,
	most: 1000,
	thumbs: 1,
	slides: ['s', 'w'],
	keys: [
		{ does: 'back', ...key(0, 0) },
		key(1, 1),
		key(2, 0, 0.5, 2),
		{ does: 'space', ...key(1, 2, 2) }
	]
};

test('under one thumb, a key begins at its middle, touched first, then slid to each side of the board', () => {
	const { slots, spaces } = slotsOf(ONE, 320);
	assert.deepEqual(
		slots.map(({ key: index, direction }) => [index, direction]),
		[
			[1, null],
			[1, 4],
			[1, 6],
			[2, null],
			[2, 4],
			[2, 6]
		]
	);
	at(slots[0], { x: 120, y: 96, width: 64, left: false, reach: reach(1.5 / 4, 1.5 / 3) });
	at(slots[3], { x: 180, y: 64, width: 40, left: false, reach: reach(2.25 / 4, 1 / 3) });
	assert.equal(spaces.length, 1);
	at(spaces[0], {
		key: 3,
		x: 160,
		y: 160,
		width: 64,
		direction: null,
		reach: reach(2 / 4, 2.5 / 3)
	});
});

test('a column is never wider than the design allows', () => {
	at(slotsOf({ ...ONE, most: 50 }, 320).slots[0], {
		x: 75,
		y: 96,
		width: 50,
		left: false,
		reach: reach(1.5 / 4, 1.5 / 3)
	});
});

const SPLIT = {
	columns: 5,
	rows: 1,
	row: 60,
	most: 50,
	split: 2,
	keys: [
		{ does: 'space', ...key(4, 0) },
		{ does: 'space', ...key(1, 0) },
		{ does: 'space', ...key(3, 0) },
		key(0, 0),
		key(2, 0)
	]
};

test('a board in two halves has one at each edge of the screen, each reached from its own side', () => {
	const { slots, spaces } = slotsOf(SPLIT, 400);
	const [first, second] = slots.filter(({ direction }) => direction === null);
	at(first, { x: 25, y: 30, width: 50, left: true, reach: reach(1 - 0.5 / 2, 0.5) });
	// 400 dp of screen for 250 dp of keys: the right half starts 150 dp further.
	at(second, { x: 275, y: 30, width: 50, left: false, reach: reach(0.5 / 2, 0.5) });
	assert.deepEqual(
		spaces.map(({ key: index, left }) => [index, left]),
		[
			[1, true],
			[0, false],
			[2, false]
		]
	);
	assert.equal(slots.length, 18, 'a touch and eight slides on both keys');
});

test('two thumbs over one block take a half each and reach it all, the space bar with either', () => {
	const design = {
		columns: 5,
		rows: 2,
		row: 60,
		most: 800,
		thumbs: 2,
		slides: [],
		keys: [key(1, 0), key(2, 0), key(3, 0), { does: 'space', ...key(1, 1, 3) }]
	};
	// Columns of 127 mm: the middle of the letters falls exactly on that of the second one.
	const { slots, spaces } = slotsOf(design, 4000);
	assert.deepEqual(
		slots.map(({ left, reach: far }) => [left, far]),
		[
			[true, 1],
			[false, 1],
			[false, 1]
		]
	);
	assert.equal(spaces.length, 2);
	at(spaces[0], { key: 3, x: 2000, y: 90, width: 60, left: true, reach: 1 });
	at(spaces[1], { key: 3, x: 2000, y: 90, width: 60, left: false, reach: 1 });
});

const sector = (turn, share, inner) => ({
	...key(1, 0, 3, 3),
	shape: 'sector',
	turn,
	share,
	inner
});
const RING = {
	columns: 5,
	rows: 4,
	row: 60,
	most: 40,
	thumbs: 1,
	slides: [],
	keys: [sector(0.25, 0.5, 0.5), sector(0.5, 0.05, 0.5), sector(0, 0.5, 0.5)]
};

test('a sector begins in the middle of its ring, turned clockwise from the top', () => {
	// Columns of 40 dp: the ring goes from 20 to 60 dp around (100, 90), its middle at 40.
	const place = (x, y) => ({ x, y, reach: reach(x / 40 / 5, y / 60 / 4) });
	const { slots } = slotsOf(RING, 320);
	at(slots[0], { ...place(140, 90), width: 40 });
	at(slots[1], { ...place(100, 130), width: 40 * 0.05 * 2 * Math.PI });
	at(slots[2], { ...place(100, 50), width: 40 });
	// Rows lower than the columns are wide: they are the ones that bound the ring.
	at(slotsOf({ ...RING, row: 20 }, 320).slots[2], {
		x: 100,
		y: 30 - 20,
		width: 20,
		reach: reach(100 / 40 / 5, 10 / 20 / 4)
	});
});

test('the size is that of the first key of letters, in tenths of a millimeter', () => {
	assert.deepEqual(size(ONE, 320), [12.7, 10.2]);
	assert.deepEqual(size({ ...ONE, keys: [ONE.keys[0], ONE.keys[2]] }, 320), [6.4, 20.3]);
	assert.deepEqual(size({ ...ONE, most: 50 }, 320), [7.9, 10.2]);
	assert.deepEqual(size({ ...RING, most: 50 }, 320), [7.9, 7.9]);
	assert.deepEqual(
		size({ ...ONE, keys: [{ ...key(0, 0, 4, 3), shape: 'disc' }, key(0, 0)] }, 320),
		[12.7, 10.2]
	);
});
