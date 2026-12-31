// tools/test/tools-codegen/t-z/touch-thumb-model.test.cjs

/**
 * ==============================================================================
 * MODULE: Thumb Movement Model Behavior
 * DESCRIPTION:
 * thumb-model.cjs gives a time to each movement of a thumb. The figures of the
 * studies it names are written here a second time, and each time is worked out
 * from them.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const model = require('../../../codegen/touch-keyboard/thumb-model.cjs');

const near = (value, expected, message) =>
	assert.ok(Math.abs(value - expected) < 1e-9, `${message ?? ''} ${value} for ${expected}`);
/** Fitts' law through the two measures of Trudeau et al. 2012. */
const fitts = (distance, width) => model.INTERCEPT + model.SLOPE * Math.log2(distance / width + 1);
const [N, NE, E, SE, S, SW, W, NW] = [0, 1, 2, 3, 4, 5, 6, 7];

/** MacKenzie and Soukoreff 2002: the mean of the four rates, by the rate of a side and its gain. */
const MEAN_RATE = (14.6 + 15.6 + 13.8 + 14) / 4;
const EFFORT = [
	MEAN_RATE / (14.6 * 1.025),
	MEAN_RATE / (15.6 * 0.975),
	MEAN_RATE / (13.8 * 0.935),
	MEAN_RATE / (14 * 0.935),
	MEAN_RATE / (14.6 * 0.975),
	MEAN_RATE / (15.6 * 1.025),
	MEAN_RATE / (13.8 * 1.065),
	MEAN_RATE / (14 * 1.065)
];

/** A touch of the right thumb, a tenth of a meter from everything else unless said. */
const at = (x, y, more = {}) => ({
	x,
	y,
	width: 5,
	direction: null,
	left: false,
	reach: 1,
	...more
});

test('a density-independent pixel is a hundred and sixtieth of an inch', () => {
	assert.equal(model.MM_PER_DP, 0.15875);
});

test('the law of the movements goes through both measures', () => {
	near(fitts(19.6, 3.6), 271);
	near(fitts(40, 3.8), 337);
});

test('the least times are those of the study', () => {
	assert.deepEqual([model.REPEAT, model.ALTERNATE], [176, 88]);
});

test('each side has the effort of its orientation, less when it goes outward', () => {
	assert.deepEqual(model.DIRECTIONS, ['n', 'ne', 'e', 'se', 's', 'sw', 'w', 'nw']);
	for (const [side, effort] of EFFORT.entries())
		near(model.EFFORT[side], effort, model.DIRECTIONS[side]);
});

test('a mirror swaps the sides, and the vectors follow the compass', () => {
	assert.deepEqual(
		model.DIRECTIONS.map((_, side) => model.mirror(side)),
		[N, NW, W, SW, S, SE, E, NE]
	);
	const slant = Math.SQRT1_2;
	const vectors = [
		[0, -1],
		[slant, -slant],
		[1, 0],
		[slant, slant],
		[0, 1],
		[-slant, slant],
		[-1, 0],
		[-slant, -slant]
	];
	for (const [side, [x, y]] of vectors.entries()) {
		const found = model.vector(side);
		near(found[0], x, `x of ${side}`);
		near(found[1], y, `y of ${side}`);
	}
});

test('a movement heads for the nearest side, on either half of its eighth', () => {
	for (let side = 0; side < 8; side++)
		for (const aside of [-22, 0, 22]) {
			const angle = ((45 * side + aside) * Math.PI) / 180;
			assert.equal(
				model.headed(3 * Math.sin(angle), -3 * Math.cos(angle)),
				side,
				`${side}, ${aside}`
			);
		}
});

test('a place costs what the study measured there, and what lies between is shared out', () => {
	const mean = 71.1 / 6;
	const measured = [
		[0, 0, 12.6],
		[0.5, 0, 12.1],
		[1, 0, 11.5],
		[0, 1, 11.7],
		[0.5, 1, 11.9],
		[1, 1, 11.3],
		[0.25, 0, 12.35],
		[0.75, 1, 11.6],
		[0.5, 0.25, 12.05],
		// Beyond the keys, the nearest place counts.
		[-1, -1, 12.6],
		[2, 3, 11.3]
	];
	for (const [x, y, rate] of measured) near(model.reach(x, y), mean / rate, `${x}, ${y}`);
});

test('a slide is one more movement, that may end anywhere in its eighth', () => {
	assert.equal(model.SLIDE, 7);
	const bits = Math.log2(7 / (14 * Math.tan(Math.PI / 8)) + 1);
	const slide = (side) => model.INTERCEPT + model.SLOPE * bits * EFFORT[side];
	near(model.slideTime(E, false), slide(E));
	near(model.slideTime(NW, false), slide(NW));
	near(model.slideTime(E, true), slide(W), 'the left thumb');
	near(model.slideTime(NW, true), slide(NE), 'the left thumb');
});

test('one thumb takes the time of the distance, by the side and the place', () => {
	const time = (distance, width, effort) =>
		model.INTERCEPT + model.SLOPE * Math.log2(distance / width + 1) * effort;
	near(model.same(at(1, 2), at(21, 2)), time(20, 5, EFFORT[E]));
	near(model.same(at(1, 2), at(1, 22, { width: 2 })), time(20, 2, EFFORT[S]));
	near(model.same(at(16, 22), at(1, 2, { reach: 1.5 })), time(25, 5, EFFORT[NW] * 1.5));
	near(
		model.same(at(1, 2, { left: true }), at(31, 2, { left: true })),
		time(30, 5, EFFORT[W]),
		'the left thumb'
	);
});

test('the same key again takes the least time, and a slide or a wait is added', () => {
	assert.equal(model.same(at(1, 2), at(1, 2)), 176);
	near(
		model.same(at(1, 2), at(1, 2, { direction: S, extra: 40 })),
		176 + 40 + model.slideTime(S, false)
	);
	near(
		model.same(at(1, 2, { left: true }), at(1, 2, { left: true, direction: SE })),
		176 + model.slideTime(SE, true)
	);
});

test('after a slide, the thumb leaves from where it ended', () => {
	const from = at(10, 20, { direction: E });
	near(
		model.same(from, at(37, 20)),
		model.INTERCEPT + model.SLOPE * Math.log2(20 / 5 + 1) * EFFORT[E]
	);
	const down = at(10, 20, { direction: S });
	near(
		model.same(down, at(10, 57)),
		model.INTERCEPT + model.SLOPE * Math.log2(30 / 5 + 1) * EFFORT[S]
	);
	const slanted = at(0, 0, { direction: SW });
	const aside = 7 * Math.SQRT1_2;
	near(
		model.same(slanted, at(-aside - 10, aside)),
		model.INTERCEPT + model.SLOPE * Math.log2(3) * EFFORT[W]
	);
});

test('two thumbs take turns, and the second waits until it is ready', () => {
	const left = (x, more) => at(x, 0, { left: true, ...more });
	const right = (x, more) => at(x, 0, more);
	const [from, to] = [right(50), right(80)];
	assert.equal(model.shared(left(0), from, to), model.same(from, to), 'one thumb twice');
	assert.equal(model.shared(null, left(0), to), 88, 'nothing before');
	assert.equal(model.shared(right(80), left(0), right(80)), 88, 'back in time');
	assert.equal(model.shared(null, left(0), right(80, { extra: 100 })), 100, 'a key held');
	const far = model.same(right(-300), right(80)) - 88;
	assert.ok(far > 88);
	near(model.shared(right(-300), left(0), right(80)), far, 'a long way back');
	assert.equal(model.shared(left(-300), left(0), right(80)), 88, 'the other thumb was there');
	near(
		model.shared(null, left(0), right(80, { direction: SW, extra: 30 })),
		30 + model.slideTime(SW, false)
	);
	near(
		model.shared(null, right(0), left(80, { direction: SW })),
		model.slideTime(SW, true),
		'the left thumb slides'
	);
});
