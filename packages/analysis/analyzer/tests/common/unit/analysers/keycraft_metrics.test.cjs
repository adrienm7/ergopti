// packages/analysis/analyzer/tests/common/unit/analysers/keycraft_metrics.test.cjs

/**
 * ==============================================================================
 * MODULE: keycraft Metrics
 * DESCRIPTION:
 * Hand-worked checks of keycraft's metrics (analyser scores documentation,
 * « keycraft ») on its 42-key grid. The published way to read one layout's
 * metrics is referenceTables: with one layout given twice as the reference set,
 * each median is that layout's own value.
 *
 * WHAT IS CHECKED:
 * 1. Hand, finger, column, row and pinky loads against their targets.
 * 2. Same-finger, lateral-stretch and scissor bigrams and skipgrams.
 * 3. Every trigram class and the sums made of them.
 * 4. The corpus: lower case, white space, totals that count untyped n-grams.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { TOLERANCE } = require('../lib/analysis_scores_layouts.cjs');

const check = createChecks('analysers: keycraft_metrics');
const { scores: S, data } = loadAnalysis();

const GRID_KEYS = 42;

const CLASSES = [
	'RED-WEAK',
	'RED-SFS',
	'RED-NML',
	'ALT-SFS',
	'ALT-NML',
	'2RL-SFB',
	'2RL-IN',
	'2RL-OUT',
	'3RL-SFB',
	'3RL-IN',
	'3RL-OUT'
];
const PAIRS = ['SFB', 'LSB', 'FSB', 'HSB', 'SFS', 'LSS', 'FSS', 'HSS'];
const FINGERS = Array.from({ length: 10 }, (_, i) => `F${i}`);
const COLUMNS = Array.from({ length: 12 }, (_, i) => `C${i}`);
const METRICS = [
	...PAIRS,
	...CLASSES,
	...FINGERS,
	...COLUMNS,
	'RED',
	'ALT',
	'2RL',
	'3RL',
	'FLW',
	'IN:OUT',
	'R0',
	'R1',
	'R2',
	'R3',
	'RLD',
	'H0',
	'H1',
	'HLD',
	'FLD',
	'POH'
];

// ===========================
// ======= 1/ Helpers ========
// ===========================

/**
 * @param {object} at - Grid key index (12 per row, thumbs from 36) to character.
 * @returns {string} The 42 keys of a reference layout, space for an empty one.
 */
function grid(at) {
	return Array.from({ length: GRID_KEYS }, (_, k) => at[k] || ' ').join('');
}

/**
 * Every metric of one layout on one corpus.
 * @param {object} at - Keys, as grid().
 * @param {object} corpus - Count tables (chars, bigrams, trigrams).
 * @param {string} [type] - rowstag, anglemod, ortho or colstag.
 * @returns {object} Metric to value.
 */
function metrics(at, corpus, type = 'rowstag') {
	const { model } = data.analysers.keycraft;
	const layout = { name: 'test', type, keys: grid(at) };
	model.reference_layouts = [layout, layout];
	model.weights = Object.fromEntries(METRICS.map((m) => [m, 1]));
	return S.referenceTables({ chars: {}, bigrams: {}, trigrams: {}, ...corpus }).keycraft.medians;
}

/**
 * Asserts the named metrics, to floating point.
 * @param {object} got - All metrics.
 * @param {object} expected - Metric to value.
 * @param {string} [what] - Label.
 */
function near(got, expected, what = '') {
	for (const [name, value] of Object.entries(expected))
		assert.ok(
			Math.abs(got[name] - value) < TOLERANCE,
			`${what} ${name}: ${got[name]}, expected ${value}`
		);
}

/**
 * @param {string[]} names - Metric names.
 * @returns {object} Each at zero.
 */
const zeros = (names) => Object.fromEntries(names.map((n) => [n, 0]));

// ========================
// ======= 2/ Loads =======
// ========================

check('loads are shares of the three main rows; thumbs count in row 3 only', () => {
	// p on the top left corner, q below-right of it, r right of the middle on
	// the bottom row, s on the right pinky's home, t on the space thumb.
	const got = metrics(
		{ 0: 'p', 13: 'q', 30: 'r', 22: 's', 39: 't' },
		{ chars: { p: 90, q: 20, r: 40, s: 50, t: 100 } }
	);
	near(got, {
		H0: 55,
		H1: 45,
		HLD: 10,
		...zeros(FINGERS),
		F0: 55,
		F6: 20,
		F9: 25,
		...zeros(COLUMNS),
		C0: 45,
		C1: 10,
		C6: 20,
		C10: 25,
		R0: 45,
		R1: 35,
		R2: 20,
		R3: 50,
		// (45 - 17.5) - (35 - 75) + (20 - 7.5)
		RLD: 80,
		// Pinkies above 7 (48 and 18), |20 - 17| on the right index and the other
		// targets 10, 16, 17, 16, 10 missed whole.
		FLD: 48 + 18 + 3 + 10 + 16 + 17 + 16 + 10,
		// The corner costs 2 per key; the other two pinky keys cost nothing.
		POH: 90
	});
});

check('a corpus the layout types nothing of has zero loads', () => {
	const got = metrics({ 13: 'a' }, { chars: { z: 3 } });
	near(got, {
		H0: 0,
		H1: 0,
		HLD: 100,
		POH: 0,
		RLD: 75 - 17.5 - 7.5,
		// An idle pinky is not penalised.
		FLD: 10 + 16 + 17 + 17 + 16 + 10
	});
});

check('the pinky penalty is per key off the home key', () => {
	// 2 for the top outer corners, 1.5 inside them, 1 for the outer home column.
	for (const [key, penalty] of [
		[1, 1.5],
		[12, 1],
		[11, 2],
		[34, 1.5],
		[23, 1]
	])
		near(metrics({ [key]: 'a' }, { chars: { a: 7 } }), { POH: penalty * 100 }, `key ${key}`);
});

check('a character on two keys is kept on the first', () => {
	near(metrics({ 14: 'a', 20: 'a' }, { chars: { a: 1 } }), { H0: 100, H1: 0 });
});

// ==========================
// ======= 3/ Bigrams =======
// ==========================

check('same-finger bigrams count both orders, never a repeated key', () => {
	// a and z share the left pinky; « aa » is one key; y is typed by no key and
	// still counts in the total.
	const got = metrics(
		{ 13: 'a', 1: 'z' },
		{
			chars: { a: 1, z: 1 },
			bigrams: { az: 1, za: 2, aa: 4, ay: 3 },
			trigrams: { aaz: 1, zza: 2, aza: 4, yaz: 3 }
		}
	);
	// Skipgrams: the two ends of each trigram.
	near(got, { SFB: 30, SFS: 100 * ((1 + 2) / 10) });
});

check('lateral stretches need the finger pair and the column distance', () => {
	// [first key, second key, board, stretched]
	const cases = [
		[15, 17, 'rowstag', true],
		[17, 15, 'rowstag', true],
		[15, 16, 'rowstag', false],
		// Row stagger: top column 5 to home column 3 is 1.75 keys, 2 on ortho.
		[15, 5, 'rowstag', false],
		[5, 15, 'rowstag', false],
		[15, 5, 'ortho', true],
		[5, 15, 'ortho', true],
		[5, 15, 'anglemod', false],
		// Bottom column 5 to home column 3 is 2.5 keys.
		[29, 15, 'rowstag', true],
		// Ring and index need 3.5 keys.
		[14, 17, 'rowstag', false],
		[2, 29, 'rowstag', true],
		[2, 29, 'ortho', false],
		// keycraft's fixed bottom-row stretches, in one direction.
		[1, 26, 'rowstag', true],
		[26, 1, 'rowstag', false],
		[2, 27, 'rowstag', true],
		[3, 28, 'rowstag', true],
		[3, 28, 'anglemod', true],
		[28, 3, 'anglemod', false],
		[1, 26, 'anglemod', false],
		[1, 26, 'ortho', false],
		[1, 26, 'colstag', false]
	];
	for (const [first, second, type, stretched] of cases) {
		const got = metrics(
			{ [first]: 'a', [second]: 'b' },
			{ chars: { a: 1, b: 1 }, bigrams: { ab: 1 }, trigrams: { axb: 1 } },
			type
		);
		// x is untyped: only the skipgram « ab » remains.
		const value = stretched ? 100 : 0;
		const skip = metrics(
			{ [first]: 'a', [second]: 'b' },
			{ chars: { a: 1, b: 1, x: 1 }, trigrams: { axb: 1 } },
			type
		);
		near(got, { LSB: value }, `${type} ${first}-${second}`);
		near(skip, { LSS: value }, `${type} ${first}-${second}`);
	}
});

check('full scissors join the top and bottom rows, half scissors adjacent ones', () => {
	// [key, key, full, half]
	const cases = [
		// Left: bottom middle with top pinky; home middle with top pinky; bottom
		// middle with home pinky.
		[27, 1, true, false],
		[15, 1, false, true],
		[27, 13, false, true],
		// Right: the same three.
		[32, 10, true, false],
		[20, 10, false, true],
		[32, 22, false, true],
		// Range ends: the last key of each row block.
		[35, 9, true, false],
		[33, 11, true, false],
		[27, 5, true, false],
		[15, 5, false, true],
		[27, 17, false, true],
		[32, 23, false, true],
		[20, 11, false, true],
		[26, 0, true, false],
		[32, 6, true, false],
		// Index first over middle is no scissor; the left pinky below the ring
		// is a full one only.
		[28, 2, false, false],
		[24, 2, true, false]
	];
	for (const [first, second, full, half] of cases) {
		const got = metrics(
			{ [first]: 'a', [second]: 'b' },
			{ chars: { a: 1, b: 1 }, bigrams: { ab: 2, ba: 1, aa: 1 }, trigrams: { axb: 1 } }
		);
		const label = `${first}-${second}`;
		near(got, { FSB: full ? 75 : 0, HSB: half ? 75 : 0 }, label);
		near(got, { FSS: full ? 100 : 0, HSS: half ? 100 : 0 }, label);
	}
});

check('a key the corpus never types makes no pair', () => {
	// Ids follow the characters: m, a, q. Key 26 is empty and key 13 holds x,
	// which the corpus lacks: neither may stand for another character.
	const got = metrics(
		{ 1: 'a', 13: 'x', 5: 'm', 8: 'q' },
		{
			chars: { m: 1, a: 1, q: 1 },
			bigrams: { mq: 5, ma: 1 },
			trigrams: { myq: 5 }
		}
	);
	near(got, { SFB: 0, LSB: 0, SFS: 0, LSS: 0 });
});

// ===========================
// ======= 4/ Trigrams =======
// ===========================

// Left: a pinky, b ring, c middle, d and e index, t thumb. Right: f and g
// index, h middle, i ring, j pinky.
const HANDS = {
	// The first key of the grid, a second left pinky.
	0: 'z',
	13: 'a',
	14: 'b',
	15: 'c',
	16: 'd',
	17: 'e',
	36: 't',
	39: 'u',
	18: 'f',
	19: 'g',
	20: 'h',
	21: 'i',
	22: 'j'
};

const TRIGRAMS = {
	'ALT-NML': ['afb', 'afa', 'hai', 'aub'],
	'ALT-SFS': ['dfe', 'fag'],
	'3RL-SFB': ['aab', 'abb', 'dec', 'fgh', 'zab', 'azb', 'baz'],
	'3RL-IN': ['abc', 'bcd', 'jih', 'ihf'],
	'3RL-OUT': ['cba', 'dcb', 'hij', 'fhi'],
	'RED-WEAK': ['acb', 'aba', 'bac', 'hji', 'jhj'],
	'RED-SFS': ['dce', 'fhg'],
	'RED-NML': ['adb', 'dab', 'bad', 'dcd', 'atb', 'hfj', 'fjh', 'hjf'],
	'2RL-SFB': ['aaf', 'def', 'fde', 'faa'],
	'2RL-IN': ['abf', 'jha', 'fab', 'ajh'],
	'2RL-OUT': ['baf', 'hja', 'fba', 'ahj']
};

check('each trigram falls in its documented class', () => {
	const chars = Object.fromEntries(Object.values(HANDS).map((c) => [c, 1]));
	for (const [name, list] of Object.entries(TRIGRAMS))
		for (const trigram of list) {
			const got = metrics(HANDS, { chars, trigrams: { [trigram]: 1 } });
			near(got, { ...zeros(CLASSES), [name]: 100 }, trigram);
		}
});

check('the class sums, flow and in-to-out ratio', () => {
	// Distinct counts, one trigram per class, and one the layout cannot type.
	const counts = {
		acb: 1,
		dce: 2,
		adb: 4,
		dfe: 8,
		afb: 16,
		aaf: 32,
		abf: 64,
		baf: 128,
		aab: 256,
		abc: 512,
		cba: 1024,
		aby: 2048
	};
	const got = metrics(HANDS, { trigrams: counts });
	const share = (n) => (100 * n) / 4095;
	near(got, {
		RED: share(1 + 2 + 4),
		ALT: share(8 + 16),
		'2RL': share(32 + 64 + 128),
		'3RL': share(256 + 512 + 1024),
		FLW: share(64 + 128 + 512 + 1024 + 16),
		'IN:OUT': (64 + 512) / (128 + 1024),
		'2RL-IN': share(64),
		'3RL-OUT': share(1024)
	});
});

// =========================
// ======= 5/ Corpus =======
// =========================

check('upper case counts with lower case, one code point for the dotted I', () => {
	const layout = { 13: 'a', 19: 'b', 5: 'i' };
	near(metrics(layout, { chars: { a: 1, A: 2, b: 1, İ: 4 } }), { H0: 87.5, H1: 12.5 });
});

check('white space is a reset and counts in no total', () => {
	// Only « az » and « za » hold no white space.
	const got = metrics(
		{ 13: 'a', 1: 'z' },
		{
			chars: { a: 2, z: 2, ' ': 9, '\u00a0': 9 },
			bigrams: { az: 1, za: 1, 'a ': 7, ' a': 7, '\u202fz': 7 },
			trigrams: { aza: 1, 'a z': 7, ' az': 7, 'az\u00a0': 7 }
		}
	);
	near(got, { H0: 100, SFB: 100, SFS: 0, '3RL-SFB': 100 });
});

check('a triple ending in white space is no other triple', () => {
	// « aba » is a weak redirection; « ab » before a no-break space is nothing.
	const got = metrics(HANDS, {
		chars: { a: 1, b: 1 },
		trigrams: { aba: 1, 'ab\u00a0': 7 }
	});
	near(got, { ...zeros(CLASSES), 'RED-WEAK': 100 });
});

check('a corpus without a pair or a triple counts their shares as 0', () => {
	near(metrics(HANDS, { chars: { a: 1 } }), { ...zeros(PAIRS), ...zeros(CLASSES), FLW: 0 });
});
