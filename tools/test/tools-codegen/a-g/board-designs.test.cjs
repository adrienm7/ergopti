// tools/test/tools-codegen/a-g/board-designs.test.cjs

/**
 * ==============================================================================
 * MODULE: Board Designs Tests
 * DESCRIPTION:
 * The boards the phones read are those of board-designs.cjs: each key stands where
 * its design puts it, with the same look, the same action and the same signs.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { board, committed, tool } = require('../helpers/touch-boards.cjs');

const designs = tool('board-designs.cjs');
const { slotsOf } = tool('board-slots.cjs');
const { DIRECTIONS } = tool('thumb-model.cjs');

const FILES = {
	BRAILLE: ['board-braille'],
	CHORDS: ['board-chords'],
	HONEYCOMB: ['board-honeycomb'],
	LOOPS: ['board-loops'],
	MORSE_ONE: ['board-morse-one'],
	MORSE_TWO: ['board-morse-two'],
	NINE: ['board-nine'],
	ONE_THUMB: ['board-thumb', 'board-thumb-fr'],
	PAIRS: ['board-ergopti'],
	PEN: ['board-pen'],
	TWELVE: ['board-twelve'],
	TWO_THUMBS: ['board-thumbs'],
	WHEEL: ['board-wheel']
};
const FRAME = ['columns', 'rows', 'row', 'most', 'split', 'guess', 'way'];
const pick = (from, names) => Object.fromEntries(names.map((name) => [name, from[name]]));

/** A key of a file without the letters the search gave it. */
const placed = ({ tap: _, slides: __, seldom: ___, ...place }) => place;

for (const [name, ids] of Object.entries(FILES))
	for (const id of ids)
		test(`${id} is drawn as its design says`, () => {
			const design = designs[name];
			const file = board(id);
			assert.deepEqual(pick(file, FRAME), pick(design, FRAME));
			assert.equal(file.keys.length, design.keys.length);
			design.keys.forEach((key, i) =>
				// The pen's keys have their letters already; the search fills the others.
				assert.deepEqual(key.tap ? file.keys[i] : placed(file.keys[i]), key, `key ${i}`)
			);
		});

test('board-scan has the frame of its design and its signs, in the order the light meets the letters', () => {
	const file = board('board-scan');
	assert.deepEqual(pick(file, FRAME), pick(designs.SCAN, FRAME));
	const signs = file.keys
		.filter(({ numbers }) => numbers?.tap)
		.sort((a, b) => a.x + a.y - b.x - b.y || a.y - b.y)
		.map(({ numbers }) => numbers.tap);
	assert.deepEqual(signs, designs.SCAN.numbers);
	assert.deepEqual(
		file.keys
			.filter(({ does }) => does)
			.map(({ does }) => does)
			.sort(),
		Object.keys(designs.SCAN.doing).sort()
	);
});

test('a slide goes to four sides on the boards of rare slides, to eight on the others', () => {
	const sides = (design) =>
		new Set(
			slotsOf(design, 390)
				.slots.filter(({ direction }) => direction !== null)
				.map(({ direction }) => DIRECTIONS[direction])
		);
	for (const name of ['ONE_THUMB', 'TWO_THUMBS', 'HONEYCOMB', 'WHEEL'])
		assert.deepEqual([...sides(designs[name])], ['n', 'e', 's', 'w'], name);
	for (const name of ['PAIRS', 'NINE', 'TWELVE'])
		assert.deepEqual([...sides(designs[name])], DIRECTIONS, name);
});

test('the scanned board counts one erased character in thirty and one capital in twenty-five', () => {
	assert.deepEqual(designs.SCAN.doing, {
		space: null,
		back: 1 / 30,
		shift: 1 / 25,
		star: 1 / 60,
		alt: 1 / 80,
		enter: 1 / 100
	});
});

test('every loop writes something: the letters of all boards, the accents left and the signs', () => {
	const { letters, signs } = committed('loops.json');
	assert.deepEqual([...letters].sort(), [...designs.CHARACTERS, ...designs.LOOPS.more].sort());
	assert.deepEqual([...signs].sort(), [...designs.LOOPS.numbers].sort());
});

test('a guessing board writes the punctuation by slides down, the most used first', () => {
	for (const id of ['board-nine', 'board-twelve']) {
		const down = board(id)
			.keys.filter(({ does }) => !does)
			.map(({ slides }) => slides.s);
		assert.deepEqual(down, designs.BELOW.slice(0, down.length), id);
	}
	assert.equal(designs.BELOW.length, 12);
});
