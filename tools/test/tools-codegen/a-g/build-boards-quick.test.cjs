// tools/test/tools-codegen/a-g/build-boards-quick.test.cjs

/**
 * ==============================================================================
 * MODULE: Boards Without A Search Tests
 * DESCRIPTION:
 * What build-boards.cjs works out without the letters of a search: the boards whose
 * keys are signals, the scanned one, the places held and the share of the slides.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { board, committed, generator, tool } = require('../helpers/touch-boards.cjs');

const { mistakes } = tool('slide-errors.cjs');
const { BOARDS, answers, build, placesOf, slidesOf } = generator();
const figures = committed('boards', 'figures.json').boards;

for (const id of Object.keys(figures).filter((name) => !figures[name].size))
	test(`${id} is that of its design, without a figure`, () => {
		const { file, figures: found } = build(id);
		assert.equal(JSON.stringify(file), JSON.stringify(board(id)));
		assert.deepEqual(found, figures[id]);
	});

test('an accent without a place is held on its letter, a sign without one on the comma', () => {
	const slots = [
		{ key: 0, direction: null, name: 'e' },
		{ key: 0, direction: 2, name: ',' }
	];
	const places = placesOf(new Map([[0, { tap: 'e', e: ',' }]]), slots);
	assert.deepEqual(places.get('e'), slots[0]);
	assert.deepEqual(places.get('é'), { ...slots[0], extra: 320 });
	assert.deepEqual(places.get('?'), { ...slots[1], extra: 320 });
});

test('the slides of a board are counted without the space', () => {
	const threes = [
		['..a', 0.5],
		['..b', 0.25],
		['.. ', 0.25]
	];
	assert.equal(slidesOf(new Map([[0, { tap: 'a', n: 'b' }]]), threes).slid, 33.3);
	assert.deepEqual(
		slidesOf(
			new Map([
				[0, { tap: 'a' }],
				[1, { tap: 'b' }]
			]),
			threes
		),
		{
			slid: 0,
			missed: 0
		}
	);
});

test('the slides missed are given in hundredths of a percent', () => {
	const threes = [
		['..a', 0.5],
		['..b', 0.5],
		['.. ', 0.99]
	];
	const { missed } = slidesOf(new Map([[0, { tap: 'a', n: 'b' }]]), threes);
	const exact = (100 * mistakes(0.5, [0.5], 1)) / (1 - 0.99);
	assert.ok(Math.abs(missed - exact) <= 0.005 + 1e-9, `${missed}, not ${exact}`);
});

test('of two neighbors written as often, the left one is touched', () => {
	const [[, ...first], ...others] = BOARDS['board-ergopti'].pairs;
	BOARDS.even = { ...BOARDS['board-ergopti'], pairs: [['λμ', ...first], ...others] };
	try {
		const [{ tap, slides }] = build('even').file.keys;
		assert.deepEqual([tap, slides], ['λ', { e: 'μ' }]);
	} finally {
		delete BOARDS.even;
	}
});

test('each board has the name and the words its settings show', () => {
	for (const [id, { name, hint, languages }] of Object.entries(BOARDS)) {
		const file = board(id);
		assert.deepEqual([name, hint, languages], [file.name, file.hint, file.languages]);
	}
});
