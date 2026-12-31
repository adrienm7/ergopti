// tools/test/tools-codegen/t-z/touch-train-pen.test.cjs

/**
 * ==============================================================================
 * MODULE: Training Of The Drawn Letters Behavior
 * DESCRIPTION:
 * train-pen.cjs learns to read drawn letters. Each of its steps is worked out by
 * hand on a net of a few weights, and the whole on a file of fifteen letters.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');
const { Net, featuresOf } = require('../../../codegen/touch-keyboard/pen-net.cjs');
const shapes = require('../../../codegen/touch-keyboard/pen-shapes.cjs');

const SCRIPT = 'touch-keyboard/train-pen.cjs';
const OUT = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'pen.json'
);
const FILE = '/letters.txt';
const near = (value, expected, message, within = 1e-6) =>
	assert.ok(Math.abs(value - expected) < within, `${message}: ${value} for ${expected}`);
const { Adam, bend, judge, learn } = load(SCRIPT).exports;

// ==================================
// ==================================
// ======= 1/ The letters read =======
// ==================================
// ==================================

/** The digest of the published file, given to the small ones written here. */
const PUBLISHED = 'cc56f72f8477e763dd06a44746ba05a679e9232468aac93b3a7aad46a0300d61';
const asPublished = {
	'node:crypto': {
		createHash: (name) => {
			assert.equal(name, 'sha256');
			return {
				update: () => ({
					digest: (form) => {
						assert.equal(form, 'hex');
						return PUBLISHED;
					}
				})
			};
		}
	}
};
const run = (text, options) =>
	load(SCRIPT, { files: { [FILE]: text }, modules: asPublished, argv: [FILE], ...options });

/** One letter as the file writes it. */
const entry = (character, writer, strokes) =>
	[
		`WORD ${character} ${writer}`,
		`  NUMSTROKES ${strokes.length}`,
		...strokes.map((stroke) => `  POINTS ${stroke.length / 2} # ${stroke.join(' ')}`)
	].join('\n');

test('the file is read letter by letter, a capital as its small letter', () => {
	const text = [
		'// a comment',
		entry('B', 'trn_UJI_W01-01', [
			[1, 2, 3, 4],
			[5, 6, 7, 8]
		]),
		entry('é', 'tst_UJI_W41-01', [[-9, 10, 11, 12]]),
		entry('ñ', 'trn_UJI_W01-01', [[1, 1, 2, 2]]),
		entry('0', 'trn_UPV_W02-02', [[3, 3, 4, 4]]),
		''
	].join('\r\n');
	assert.deepEqual(run(text).exports.read(FILE), [
		{
			target: 1,
			writer: 'trn_UJI_W01-01',
			tests: false,
			strokes: [
				[1, 2, 3, 4],
				[5, 6, 7, 8]
			]
		},
		{ target: 26, writer: 'tst_UJI_W41-01', tests: true, strokes: [[-9, 10, 11, 12]] },
		{ target: 27, writer: 'trn_UPV_W02-02', tests: false, strokes: [[3, 3, 4, 4]] }
	]);
});

test('another file than the published one is refused', () => {
	const { exports } = load(SCRIPT, { files: { [FILE]: 'abc' } });
	assert.throws(() => exports.read(FILE), {
		message:
			'/letters.txt: another file, its SHA-256 is ' +
			'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
	});
});

// ========================================
// ========================================
// ======= 2/ The steps of learning =======
// ========================================
// ========================================

/** Draws these numbers in turn. */
const drawing =
	(...numbers) =>
	() =>
		numbers.shift();

test('a letter is turned, leaned and stretched by a tenth or so, its area kept', () => {
	const square = [
		[1, 0, 0, 1],
		[2, 3]
	];
	const same = bend(square, drawing(0, 0, 0));
	assert.deepEqual(same, square);
	// Turned by 0.2: the first axis, then the second one.
	const [turned] = bend(square, drawing(2, 0, 0));
	for (const [i, value] of [Math.cos(0.2), Math.sin(0.2), -Math.sin(0.2), Math.cos(0.2)].entries())
		near(turned[i], value, `turned ${i}`, 1e-12);
	const [leaned] = bend(square, drawing(0, 2, 0));
	for (const [i, value] of [1, 0, 0.24, 1].entries()) near(leaned[i], value, `leaned ${i}`, 1e-12);
	const [wide] = bend(square, drawing(0, 0, 3));
	for (const [i, value] of [Math.exp(0.3), 0, 0, Math.exp(-0.3)].entries())
		near(wide[i], value, `stretched ${i}`, 1e-12);
	// All at once: stretched and leaned, then turned.
	const [, [x, y]] = bend(square, drawing(2, 1, 3));
	const [across, down] = [2 * Math.exp(0.3) + 3 * 0.12, 3 * Math.exp(-0.3)];
	near(x, across * Math.cos(0.2) - down * Math.sin(0.2), 'x', 1e-12);
	near(y, across * Math.sin(0.2) + down * Math.cos(0.2), 'y', 1e-12);
});

test('Adam moves each weight against its mean slope, and lets the biases free', () => {
	const weights = [Float32Array.of(1, -2), Float32Array.of(4)];
	const adam = new Adam(weights);
	/** Kingma and Ba 2015, algorithm 1, on one weight. */
	const expected = [
		{ w: 1, m: 0, v: 0, decay: 3e-4 },
		{ w: -2, m: 0, v: 0, decay: 3e-4 },
		{ w: 4, m: 0, v: 0, decay: 0 }
	];
	const step = (time, pace, slopes) => {
		adam.slopes[0].set(slopes.slice(0, 2));
		adam.slopes[1].set(slopes.slice(2));
		adam.step(pace);
		for (const [i, one] of expected.entries()) {
			const slope = slopes[i] + one.decay * one.w;
			one.m = 0.9 * one.m + 0.1 * slope;
			one.v = 0.999 * one.v + 0.001 * slope ** 2;
			one.w -= (pace * one.m) / (1 - 0.9 ** time) / (Math.sqrt(one.v / (1 - 0.999 ** time)) + 1e-8);
		}
		const found = [...weights[0], ...weights[1]];
		for (const [i, one] of expected.entries()) near(found[i], one.w, `step ${time}, weight ${i}`);
		assert.deepEqual([...adam.slopes[0], ...adam.slopes[1]], [0, 0, 0], 'the slopes start again');
	};
	step(1, 0.1, [0.5, -0.001, 0]);
	step(2, 0.05, [-0.25, 0, 1e-8]);
	step(3, 0.01, [3, 0.02, -2]);
});

/** Three inputs, three hidden cells, three letters and two digits. */
const small = () =>
	new Net(3, 2, [
		Float32Array.of(0.5, -0.25, 1, 7, 7, 7, 0.75, 1, -0.5),
		Float32Array.of(0.25, 0.5, -0.25),
		Float32Array.of(1, 0.5, -0.5, 0.25, 2, -1, 0.75, 0.5, 1, -0.5, 0.5, 1, 1.5, -0.75, 0.25),
		Float32Array.of(0.1, 0.2, -0.3, 0.4, -0.5)
	]);
const LETTER = Float32Array.of(1, 0, 0.5);

/** How surprised a net is of a letter, some hidden cells kept, and made stronger for the others. */
function surprise(weights, target, kept) {
	const [first, firstBias, second, secondBias] = weights;
	const middle = [0, 1, 2].map((o) => {
		const sum = LETTER.reduce((all, v, i) => all + v * first[3 * i + o], firstBias[o]);
		return kept.includes(o) ? Math.max(0, sum) / 0.8 : 0;
	});
	const [from, to] = target < 3 ? [0, 3] : [3, 5];
	const scores = Array.from({ length: to - from }, (_, o) =>
		middle.reduce((all, v, i) => all + v * second[5 * i + from + o], secondBias[from + o])
	);
	return Math.log(scores.reduce((all, v) => all + Math.exp(v), 0)) - scores[target - from];
}

test('the slopes are those of the surprise, by the cells kept and the set of the letter', () => {
	const cases = [
		{ target: 1, drawn: [0.79, 0.1, 0.5], kept: [0, 1, 2] },
		{ target: 2, drawn: [0.1, 0.8, 0.5], kept: [0, 2] },
		{ target: 4, drawn: [0.9, 0.2, 0.3], kept: [1, 2] },
		{ target: 0, drawn: [0.9, 0.9, 0.9], kept: [] }
	];
	for (const { target, drawn, kept } of cases) {
		const net = small();
		const slopes = net.weights.map((part) => new Float32Array(part.length).fill(1));
		learn(net, slopes, { letter: LETTER, target }, drawing(...drawn), 0.25);
		const weights = small().weights.map((part) => Array.from(part));
		for (const [part, all] of weights.entries())
			for (let i = 0; i < all.length; i++) {
				const [was, aside] = [all[i], 1e-5];
				all[i] = was + aside;
				const more = surprise(weights, target, kept);
				all[i] = was - aside;
				const less = surprise(weights, target, kept);
				all[i] = was;
				// Added to what the other letters left there, for the share of this one.
				const slope = (0.25 * (more - less)) / (2 * aside);
				near(slopes[part][i], 1 + slope, `letter ${target}, part ${part}, weight ${i}`);
			}
	}
});

test('scores too high for an exponential are still learned from', () => {
	const net = small();
	net.weights[3].set([2000, 1990, 0]);
	const slopes = net.weights.map((part) => new Float32Array(part.length));
	learn(net, slopes, { letter: LETTER, target: 0 }, () => 0.9, 1);
	const rare = Math.exp(-10) / (1 + Math.exp(-10));
	near(slopes[3][0], -rare, 'the one meant');
	near(slopes[3][1], rare, 'the other one');
});

test('the figures are the letters read right, among the first three, and the digits', () => {
	/** A net that knows each letter by its first point, and gives better scores to as many others as said. */
	const ranks = new Map();
	const judged = {
		middle: (features) => features[296 - 8],
		setOf: (target) => (target < 27 ? [0, 27] : [27, 37]),
		scores: (key) => {
			const [target, better] = ranks.get(Math.round(key * 1e4));
			const from = target < 27 ? 0 : 27;
			const all = new Float32Array(37).fill(5);
			for (let i = 0; i < better; i++) all[from + ((target - from + 1 + i) % 10)] = 6;
			// The other set never counts.
			all[target < 27 ? 30 : 3] = 9;
			return all;
		}
	};
	const letters = [
		[0, 0],
		[1, 0],
		[26, 0],
		[2, 1],
		[3, 2],
		[4, 3],
		[27, 0],
		[36, 0],
		[28, 1]
	].map(([target, better], i) => {
		// Each letter is known by where its first point is.
		const strokes = [
			[i + 1, 0, 0, 0],
			[20, 0, 20, 20]
		];
		ranks.set(Math.round(featuresOf(strokes)[296 - 8] * 1e4), [target, better]);
		return { target, strokes };
	});
	assert.deepEqual(judge(judged, letters), { letters: 50, amongThree: 83.3, digits: 66.7 });
});

// ================================
// ================================
// ======= 3/ The whole run =======
// ================================
// ================================

const LEARNED = [...'abcdefghijkl012'];
const strokesOf = (character) => shapes[character].map((stroke) => stroke.split(' ').map(Number));
const written = [
	...LEARNED.map((character) => entry(character, 'trn_UJI_W01-01', strokesOf(character))),
	entry('a', 'tst_UJI_W41-01', strokesOf('a')),
	entry('b', 'tst_UJI_W41-01', strokesOf('c')),
	entry('1', 'tst_UJI_W41-01', strokesOf('1'))
].join('\n');

test('requiring the training writes and prints nothing', () => {
	const { writes, logs, exit } = load(SCRIPT);
	assert.deepEqual([[...writes.keys()], logs, exit], [[], [], null]);
});

test('the weights of a file are those of its writers of the first part, and always the same', () => {
	const { writes, logs } = run(written, { main: true });
	assert.deepEqual([...writes.keys()], [OUT]);
	const text = writes.get(OUT);
	const kept = JSON.parse(text);
	assert.equal(text, `${JSON.stringify(kept, null, '\t')}\n`);
	assert.deepEqual(Object.keys(kept), [
		'_comment',
		'figures',
		'letters',
		'digits',
		'first',
		'second'
	]);
	assert.match(kept._comment, /train-pen\.cjs.*UJI Pen Characters.*CC BY 4\.0/);
	assert.deepEqual([kept.letters, kept.digits], ['abcdefghijklmnopqrstuvwxyzé', '0123456789']);
	assert.equal(kept.first.bias.length, 48);
	// Forty steps are too few to read « a » first; « b » is drawn as a « c » and never read.
	assert.deepEqual(kept.figures, { letters: 0, amongThree: 50, digits: 100 });
	assert.equal(logs.length, 1);
	const net = Net.of(kept);
	const scores = net.scores(net.middle(featuresOf(strokesOf('a'))));
	const known = { 0: 0.44099, 1: 0.13485, 12: -0.24586, 27: 0.16393, 28: -0.09466, 36: -0.11731 };
	for (const [i, value] of Object.entries(known)) near(scores[i], value, `score ${i}`, 1e-3);
});
