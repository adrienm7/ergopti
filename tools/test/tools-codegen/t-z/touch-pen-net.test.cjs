// tools/test/tools-codegen/t-z/touch-pen-net.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters Drawn With A Finger Behavior
 * DESCRIPTION:
 * pen-net.cjs turns a drawing into numbers and reads them with its weights. The
 * lines drawn here are simple enough for their numbers to be worked out by hand.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { INPUTS, Net, featuresOf, packed } = require('../../../codegen/touch-keyboard/pen-net.cjs');

const SIDE = 6;
const TURNS = 8;
const CELLS = SIDE * SIDE * TURNS;

const near = (value, expected, message, within = 1e-5) =>
	assert.ok(Math.abs(value - expected) < within, `${message}: ${value} for ${expected}`);

/** What lies on the grid, before its square root: row, column, direction, amount. */
const laid = (features) =>
	[...features.subarray(0, CELLS)].flatMap((value, i) =>
		value ** 2 < 1e-5
			? []
			: [[Math.floor(i / TURNS / SIDE), Math.floor(i / TURNS) % SIDE, i % TURNS, value ** 2]]
	);
const whole = (features) => [...features.subarray(CELLS)];

function matches(strokes, expected) {
	const found = laid(featuresOf(strokes));
	assert.deepEqual(
		found.map((cell) => cell.slice(0, 3)),
		expected.map((cell) => cell.slice(0, 3))
	);
	for (const [i, cell] of expected.entries()) near(found[i][3], cell[3], `cell ${i}`);
}
const COLUMNS = [0, 1, 2, 3, 4, 5];

test('a drawing is 296 numbers', () => {
	assert.equal(INPUTS, 296);
	assert.equal(featuresOf([[0, 0, 1, 1]]).length, 296);
});

test('a line across the letter is shared among the two rows around it, in its direction', () => {
	// Of length 1, in 24 steps, four of them on each column, halfway between the rows 2 and 3.
	for (const [line, direction] of [
		[[20, 5, 30, 5], 0],
		[[30, 5, 20, 5], 4]
	])
		matches(
			[line],
			[2, 3].flatMap((row) => COLUMNS.map((column) => [row, column, direction, 1 / 12]))
		);
	for (const [line, direction] of [
		[[5, 20, 5, 30], 2],
		[[5, 30, 5, 20], 6]
	])
		matches(
			[line],
			COLUMNS.flatMap((row) => [2, 3].map((column) => [row, column, direction, 1 / 12]))
		);
});

test('a line between two directions is shared between both', () => {
	const slope = Math.tan(Math.PI / 8);
	const shares = (line) => {
		const byTurn = new Array(TURNS).fill(0);
		for (const [, , turn, amount] of laid(featuresOf([line]))) byTurn[turn] += amount;
		return byTurn;
	};
	const long = Math.hypot(1, slope);
	const halves = (first, second) =>
		COLUMNS.concat(6, 7).map((turn) => (turn === first || turn === second ? long / 2 : 0));
	for (const [line, first, second] of [
		[[0, 0, 1, slope], 0, 1],
		[[0, 0, 1, -slope], 7, 0]
	])
		for (const [turn, amount] of shares(line).entries())
			near(amount, halves(first, second)[turn], `${line}, ${turn}`, 1e-4);
	// A quarter of the way from the direction 1 to the direction 2.
	const angle = ((1.25 / TURNS) * 2 * Math.PI) % 7;
	const [x, y] = [Math.cos(angle), Math.sin(angle)];
	const found = shares([0, 0, x, y]);
	near(found[1], (0.75 * 1) / y, 'the nearer direction', 1e-4);
	near(found[2], (0.25 * 1) / y, 'the farther one', 1e-4);
});

test('the numbers of a drawing keep their last bit: the weights were learned from them', () => {
	const features = featuresOf([
		[
			503, 2, 419, 130, 335, 267, 251, 395, 167, 521, 87, 656, 226, 655, 374, 654, 519, 652, 657,
			652, 800, 650
		],
		[589, 409, 586, 520, 589, 632, 583, 749, 589, 857, 580, 970]
	]);
	assert.equal(features[231], 0.03106791339814663);
});

test('a line on an edge lies on the cells of that edge', () => {
	// A box drawn as its left and right sides, then as its top and bottom.
	matches(
		[
			[0, 0, 0, 10],
			[10, 0, 10, 10]
		],
		COLUMNS.flatMap((row) => [0, 5].map((column) => [row, column, 2, 1 / 6]))
	);
	matches(
		[
			[0, 0, 10, 0],
			[0, 10, 10, 10]
		],
		[0, 5].flatMap((row) => COLUMNS.map((column) => [row, column, 0, 1 / 6]))
	);
});

test('an edge leaves a millionth to the cells before it, and nothing beyond the grid', () => {
	const at = (features, row, column, turn) => features[(row * SIDE + column) * TURNS + turn] ** 2;
	const right = featuresOf([
		[0, 5],
		[10, 0, 10, 10]
	]);
	const bottom = featuresOf([
		[5, 0],
		[0, 10, 10, 10]
	]);
	for (const i of COLUMNS) {
		near(at(right, i, 4, 2), 1e-6 / 6, `row ${i}`, 1e-11);
		assert.equal(at(right, i, 0, 2), 0, `row ${i}`);
		near(at(bottom, 4, i, 0), 1e-6 / 6, `column ${i}`, 1e-11);
	}
});

test('a point near a corner is shared among four cells by its distance', () => {
	// The box is held by two dots; the step between is 1/50 long, its middle at 0.21 and 0.35.
	const strokes = [
		[0, 0],
		[100, 100],
		[20, 35, 22, 35]
	];
	const [across, down] = [0.21 * 6 - 0.5, 0.35 * 6 - 0.5 - 1];
	const cells = [
		[1, 0, 0, 0.02 * (1 - across) * (1 - down)],
		[1, 1, 0, 0.02 * across * (1 - down)],
		[2, 0, 0, 0.02 * (1 - across) * down],
		[2, 1, 0, 0.02 * across * down]
	];
	matches(strokes, cells);
});

test('a line is cut in steps of a twenty-fourth of the letter at most', () => {
	// 0.05 long: two steps, whose middles are at 0.2125 and 0.2375.
	const strokes = [
		[0, 0],
		[100, 100],
		[20, 25, 25, 25]
	];
	const column = 0.225 * 6 - 0.5;
	matches(strokes, [
		[1, 0, 0, 0.05 * (1 - column)],
		[1, 1, 0, 0.05 * column]
	]);
	// Two steps on both sides of the middle of a column: one alone would lie on that column only.
	const middle = 100 * (1.5 / 6);
	matches(
		[
			[0, 0],
			[100, 100],
			[middle - 2.5, 25, middle + 2.5, 25]
		],
		[
			[1, 0, 0, 0.025 * 0.075],
			[1, 1, 0, 0.05 - 2 * 0.025 * 0.075],
			[1, 2, 0, 0.025 * 0.075]
		]
	);
});

test('the whole tells the ends, the sides, the strokes and the length', () => {
	const cases = [
		// The first point, the last one, width and height less a half, strokes of four, length of six.
		[[[10, 20, 10, 30, 30, 30]], [-0.5, -0.25, 0.5, 0.25, 0.5, 0, 0.25, 1.5 / 6]],
		[
			[
				[0, 40, 10, 40],
				[5, 0, 5, 30]
			],
			[-0.125, 0.5, 0, 0.25, -0.25, 0.5, 0.5, 1 / 6]
		],
		[
			[
				[0, 0, 10, 0],
				[0, 0, 10, 0],
				[0, 0, 10, 0],
				[0, 0, 10, 0],
				[0, 0, 10, 0, 0, 0, 10, 0]
			],
			[-0.5, 0, 0.5, 0, 0.5, -0.5, 1, 1]
		]
	];
	for (const [strokes, expected] of cases)
		for (const [i, value] of whole(featuresOf(strokes)).entries())
			near(value, expected[i], `number ${i} of ${JSON.stringify(strokes)}`, 1e-6);
});

test('a drawing without size is only a place', () => {
	const features = featuresOf([[7, 9, 7, 9]]);
	assert.deepEqual(laid(features), []);
	assert.deepEqual(whole(features), [0, 0, 0, 0, -0.5, -0.5, 0.25, 0]);
	// The least side: a thousandth of it is a thousandth of the letter.
	const small = featuresOf([[0, 0, 1e-9, 0]]);
	near(whole(small)[4], 0.001 - 0.5, 'width', 1e-6);
});

/** Two inputs, three hidden cells, two letters and a digit. */
const small = () =>
	new Net(2, 1, [
		Float32Array.of(1, -2, 3, 4, 5, -6),
		Float32Array.of(0.5, 0.25, -1),
		Float32Array.of(1, 2, 3, 4, 5, 6, 7, 8, 9),
		Float32Array.of(10, 20, 30)
	]);

test('a net goes through its hidden cells, that never go below nothing', () => {
	const net = small();
	assert.deepEqual([net.letters, net.outputs, net.hidden], [2, 3, 3]);
	// 0.5 + 2 + 2; 0.25 - 4 + 2.5; -1 + 6 - 3.
	assert.deepEqual([...net.middle([2, 0.5])], [4.5, 0, 2]);
	assert.deepEqual([...net.middle([0, 1])], [4.5, 5.25, 0]);
	assert.deepEqual([...net.middle([1, 0])], [1.5, 0, 2]);
	assert.deepEqual([...net.scores([1, 0, 2])], [25, 38, 51]);
	assert.deepEqual([...net.scores([0, 1, 0])], [14, 25, 36]);
});

test('letters and digits are two sets', () => {
	const net = small();
	assert.deepEqual(
		[0, 1, 2].map((target) => net.setOf(target)),
		[
			[0, 2],
			[0, 2],
			[2, 3]
		]
	);
});

test('a net starts from drawn weights, smaller when more of them add up, and no bias', () => {
	let drawn = 0;
	const { weights, letters, outputs, hidden } = Net.random(3, 2, 4, () => ++drawn);
	assert.deepEqual([letters, outputs, hidden], [3, 5, 4]);
	assert.deepEqual(
		weights.map((part) => part.length),
		[296 * 4, 4, 4 * 5, 5]
	);
	near(weights[0][0], 1 / Math.sqrt(296), 'the first one', 1e-7);
	near(weights[0][1183], 1184 / Math.sqrt(296), 'the last one of the first layer');
	near(weights[2][0], 1185 / 2, 'the first one of the second layer');
	assert.deepEqual([...weights[1], ...weights[3]], new Array(9).fill(0));
});

test('each column of weights is kept as bytes, its largest one being 127', () => {
	const { first, second } = packed(small());
	const bytes = ({ weights }) => [...new Int8Array(Buffer.from(weights, 'base64'))];
	assert.deepEqual(bytes(first), [32, -51, 64, 127, 127, -127]);
	assert.deepEqual(first.scales, [0.0314961, 0.0393701, 0.0472441]);
	assert.deepEqual(first.bias, [0.5, 0.25, -1]);
	assert.deepEqual(bytes(second), [18, 32, 42, 73, 79, 85, 127, 127, 127]);
	assert.deepEqual(second.scales, [0.0551181, 0.0629921, 0.0708661]);
	assert.deepEqual(second.bias, [10, 20, 30]);
});

test('a kept net reads as the one it came from, to the rounding of its bytes', () => {
	const back = Net.of({ letters: 'ab', digits: '0', ...packed(small()) });
	assert.deepEqual([back.letters, back.outputs, back.hidden], [2, 3, 3]);
	const bytes = [
		[32, -51, 64, 127, 127, -127],
		[18, 32, 42, 73, 79, 85, 127, 127, 127]
	];
	const scales = [
		[0.0314961, 0.0393701, 0.0472441],
		[0.0551181, 0.0629921, 0.0708661]
	];
	for (const [layer, all] of bytes.entries())
		for (const [i, byte] of all.entries())
			near(back.weights[2 * layer][i], byte * scales[layer][i % 3], `weight ${i}`, 1e-6);
	assert.deepEqual([...back.weights[1]], [0.5, 0.25, -1]);
	assert.deepEqual([...back.weights[3]], [10, 20, 30]);
});
