// tools/test/tools-codegen/t-z/touch-annealing.test.cjs

/**
 * ==============================================================================
 * MODULE: Simulated Annealing Behavior
 * DESCRIPTION:
 * annealing.cjs orders a list at random and takes fewer and fewer changes for the
 * worse. The numbers drawn are given here, so each choice is worked out by hand.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { anneal, shuffle } = require('../../../codegen/touch-keyboard/annealing.cjs');

/** Draws these numbers, and refuses one more. */
function drawing(...numbers) {
	const left = [...numbers];
	const random = () => {
		assert.ok(left.length > 0, 'a number too many is drawn');
		return left.shift();
	};
	return { random, left };
}

test('a list is ordered from its end, each place taking one of those before or itself', () => {
	const list = ['a', 'b', 'c', 'd'];
	const { random, left } = drawing(0, 0.99, 0.5);
	shuffle(list, random);
	// d and a change places, c stays, then b takes the place it has.
	assert.deepEqual(list, ['d', 'b', 'c', 'a']);
	assert.deepEqual(left, []);
	const single = ['a'];
	shuffle(single, drawing().random);
	assert.deepEqual(single, ['a']);
});

test('a change for the worse is taken as often as the temperature of its step says', () => {
	// From 8 to 2 in four steps: each one is at the last over the first, to a quarter more.
	const heats = [8, 8 / Math.SQRT2, 4, 4 / Math.SQRT2];
	for (const aside of [-1e-9, 1e-9]) {
		const { random, left } = drawing(...heats.map((heat) => Math.exp(-0.5 / heat) + aside));
		const taken = [];
		anneal({ steps: 4, hot: 8, cold: 2 }, random, (takes) => taken.push(takes(0.5)));
		assert.deepEqual(
			taken,
			heats.map(() => aside < 0)
		);
		assert.deepEqual(left, []);
	}
});

test('what costs nothing more is always taken, and draws no number', () => {
	const taken = [];
	anneal({ steps: 2, hot: 8, cold: 2 }, drawing().random, (takes) =>
		taken.push(takes(0), takes(-5))
	);
	assert.deepEqual(taken, [true, true, true, true]);
});

test('a number equal to the share leaves the change', () => {
	const { random } = drawing(Math.exp(-3 / 8));
	anneal({ steps: 1, hot: 8, cold: 2 }, random, (takes) => assert.equal(takes(3), false));
});
