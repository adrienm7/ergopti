// packages/features/touch-keyboard/tests/common/unit/boards.test.js

/**
 * ==============================================================================
 * MODULE: Boards Of Big Keys
 * DESCRIPTION:
 * Holds the boards the phones draw: every letter has a place, no two keys overlap,
 * and the figures the documentation shows are those of the files, counted again by
 * the model. The search itself is only run by build-boards.cjs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');

const TOOLS = path.join(__dirname, '../../../../../../tools/codegen/touch-keyboard');
const { BOARDS, FIGURES, FOLDER, placesOf, slotsOf, speeds } = require(
	path.join(TOOLS, 'build-boards.cjs')
);
const { CHARACTERS } = require(path.join(TOOLS, 'board-designs.cjs'));
const model = require(path.join(TOOLS, 'thumb-model.cjs'));
const nine = require(path.join(TOOLS, 'nine-keys.cjs'));

const read = (name) => JSON.parse(fs.readFileSync(path.join(FOLDER, name), 'utf8'));
const figures = read(FIGURES);
const ALPHABET = [...'abcdefghijklmnopqrstuvwxyz'];

test('every board has its file, and no file is without a board', () => {
	const files = fs.readdirSync(FOLDER).filter((name) => name !== FIGURES);
	assert.deepEqual(
		files.sort(),
		Object.keys(BOARDS)
			.map((id) => `${id}.json`)
			.sort()
	);
	assert.deepEqual(Object.keys(figures.boards), Object.keys(BOARDS));
});

for (const id of Object.keys(BOARDS)) {
	const board = read(`${id}.json`);
	const writing = board.keys.filter(({ does }) => !does);

	test(`${id}: each letter is written by one gesture`, () => {
		const all = writing.flatMap(({ tap, slides }) => [tap, ...Object.values(slides)]);
		// A guessing board touches a group and slides to each of its letters.
		const single = all.filter((text) => text?.length === 1);
		for (const letter of ALPHABET)
			assert.equal(single.filter((text) => text === letter).length, 1, letter);
		if (!board.guess) assert.equal(new Set(single).size, single.length, 'a character twice');
	});

	test(`${id}: digits and the keys every keyboard needs`, () => {
		const layer = writing.flatMap(({ numbers }) => Object.values(numbers));
		for (const digit of '0123456789') assert.ok(layer.includes(digit), `${digit} is missing`);
		for (const key of ['back', 'shift', 'alt', 'star', 'space', 'enter'])
			assert.ok(
				board.keys.some(({ does }) => does === key),
				key
			);
	});

	test(`${id}: no key is over another nor beyond the board`, () => {
		const flat = board.keys.filter(({ shape }) => !shape);
		for (const key of board.keys) {
			assert.ok(key.x >= 0 && key.x + key.w <= board.columns + 1e-9);
			assert.ok(key.y >= 0 && key.y + key.h <= board.rows + 1e-9);
		}
		for (const [i, a] of flat.entries())
			for (const b of flat.slice(i + 1))
				assert.ok(
					a.x + a.w <= b.x + 1e-9 ||
						b.x + b.w <= a.x + 1e-9 ||
						a.y + a.h <= b.y + 1e-9 ||
						b.y + b.h <= a.y + 1e-9,
					`${JSON.stringify(a)} over ${JSON.stringify(b)}`
				);
	});

	if (!board.guess)
		test(`${id}: its figures are those of its letters`, () => {
			const { design, screen } = BOARDS[id];
			const { slots, spaces } = slotsOf(design, screen ?? 390);
			const keys = new Map(
				board.keys.flatMap(({ does, tap, slides }, i) => (does ? [] : [[i, { tap, ...slides }]]))
			);
			const places = placesOf(keys, slots);
			for (const character of CHARACTERS) assert.ok(places.get(character), character);
			assert.deepEqual(
				speeds((c) => places.get(c), spaces),
				figures.boards[id].speed
			);
		});
}

test('one thumb writes faster on big keys than on the keyboards of today', () => {
	for (const today of Object.values(figures.today))
		assert.ok(figures.boards['board-thumb-fr'].speed.fr > today.one.fr);
});

test('the model is that of the studies it names', () => {
	const time = (distance, width) => model.INTERCEPT + model.SLOPE * Math.log2(distance / width + 1);
	assert.equal(Math.round(time(19.6, 3.6)), 271);
	assert.equal(Math.round(time(40, 3.8)), 337);
	assert.equal(Math.min(...model.EFFORT), model.EFFORT[model.DIRECTIONS.indexOf('sw')]);
});

test('words are told apart by their keys', () => {
	const words = nine.spellings([
		['bon', 3],
		['con', 1],
		['été', 2]
	]);
	const found = (among) => nine.found(['abc', 'mno', 'et'], words, among).toFixed(4);
	assert.equal(found(1), (5 / 6).toFixed(4));
	assert.equal(found(2), '1.0000');
});
