// tools/test/tools-codegen/t-z/touch-slide-errors.test.cjs

/**
 * ==============================================================================
 * MODULE: Slides That Miss Their Side Behavior
 * DESCRIPTION:
 * slide-errors.cjs draws from one study how often a slide is read as another one.
 * The normal law is counted here by adding thin slices, and the figures of the study
 * are written a second time.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const errors = require('../../../codegen/touch-keyboard/slide-errors.cjs');

const { SPREAD } = load('touch-keyboard/slide-errors.cjs', { expose: ['SPREAD'] }).internals;
/** One slide in 180 among four directions, one in 24 among eight: two of them made each choice. */
const AMONG_FOUR = 1 - Math.sqrt((0.983 + 0.995) / 2);
const AMONG_EIGHT = 1 - Math.sqrt((0.904 + 0.935) / 2);

/** The error Abramowitz and Stegun give for the formula the module uses. */
const FORMULA = 7.5e-8;
const near = (value, expected, within = 1e-12) =>
	assert.ok(Math.abs(value - expected) <= within, `${value} for ${expected}`);

/** The share of a normal law beyond this many times its spread, on one side, by Simpson's rule. */
function tail(z) {
	const [slices, end] = [4000, z + 12];
	const step = (end - z) / slices;
	const height = (x) => Math.exp((-x * x) / 2) / Math.sqrt(2 * Math.PI);
	let sum = height(z) + height(end);
	for (let i = 1; i < slices; i++) sum += (i % 2 ? 4 : 2) * height(z + i * step);
	return (sum * step) / 3;
}

test('an angle falls outside a sector as often as the normal law says', () => {
	near(errors.outside(0), 1, 2 * FORMULA);
	for (const width of [5, 20, 45, 60, 90])
		near(errors.outside(width), 2 * tail(width / 2 / SPREAD), 2 * FORMULA);
});

test('among eight sides, the angle explains what four sides do not miss', () => {
	near(errors.outside(45), AMONG_EIGHT - AMONG_FOUR, 1e-7);
	assert.ok(errors.outside(45) <= AMONG_EIGHT - AMONG_FOUR, 'the spread is the lower bound');
});

test('the spread keeps its last digits: the boards of the repository were arranged with them', () => {
	assert.equal(SPREAD, 10.705603122711182);
});

test('a slide misses toward each neighbor, halfway to it and never beyond a quarter turn', () => {
	const toward = (degrees) => errors.outside(2 * degrees) / 2;
	const sides = (...all) => all.reduce((bits, side) => bits | (1 << side), 0);
	const cases = [
		// Which sides have a letter, the side meant, half the way to the next one, half the way to the one before.
		[[0, 1, 2, 3, 4, 5, 6, 7], 0, 22.5, 22.5],
		[[0, 2, 4, 6], 4, 45, 45],
		[[0, 1], 0, 22.5, 90],
		[[0, 1], 1, 90, 22.5],
		[[0, 3], 0, 67.5, 90],
		[[5, 0], 0, 90, 67.5],
		[[7, 0], 7, 22.5, 90],
		[[7, 2], 7, 67.5, 90],
		[[6], 6, 90, 90]
	];
	// To the last digit: these chances settle near ties between two boards.
	for (const [all, side, next, before] of cases)
		assert.equal(
			errors.chance(sides(...all), side),
			AMONG_FOUR + toward(next) + toward(before),
			`${side} among ${all}`
		);
});

test('a side without a letter is refused', () => {
	assert.throws(() => errors.chance(0b101, 1), /no letter to the side 1 of the sides 5/);
});

test('a key misses by its slides, and by its touch when it has a slide', () => {
	const none = [0, 0, 0, 0, 0, 0, 0, 0];
	assert.equal(errors.mistakes(0.5, none, 0), 0, 'a touch alone cannot slip');
	near(errors.mistakes(0.5, none, 0b1), 0.5 * AMONG_FOUR);
	const slides = [0.1, 0, 0.2, 0, 0.7, 0, 0, 0.3];
	near(
		errors.mistakes(0.5, slides, 0b10000101),
		0.5 * AMONG_FOUR +
			0.1 * errors.chance(0b10000101, 0) +
			0.2 * errors.chance(0b10000101, 2) +
			0.3 * errors.chance(0b10000101, 7)
	);
});

test('a mistake costs three movements', () => {
	assert.equal(errors.REPAIR, 690);
});
