// packages/analysis/analyzer/tests/common/unit/session/key_report.test.cjs

/**
 * ==============================================================================
 * MODULE: Per-Key Report
 * DESCRIPTION:
 * The `keys` of an analysis share each event between the keys that make it
 * ({analyzer}/layout-analysis.md, « keys » and « Graded costs »). Every
 * key pair and trigram of these tiny tables is classified by hand from the
 * metric definitions, and each key's part is then a plain share of its count.
 *
 * WHAT IS CHECKED:
 * 1. Events: presses, bad events, rolls, alternation and grades per key.
 * 2. Loads: travel, finger imbalance, pinky load and outer column, thumbs and
 *    a corpus nobody can type included.
 * 3. Worst groups: the three heaviest of each key, in order, and which events
 *    list them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { CODE_OF, QWERTY, assertNear, assertPerKey } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: key_report');
const { engine } = loadAnalysis();

// The keys of a pair, of a skipgram's two ends or of a redirect share it equally.
const PAIR = 2;
const TRIPLE = 3;
const UNIT_MM = 19.05;

// ===========================
// ======= 1/ Helpers ========
// ===========================

const measure = (ngrams, options) =>
	engine.measure(QWERTY, ngrams, { keyboard: 'ortho', ...options });

const sum = (values) => values.reduce((total, value) => total + value, 0);

/** One value of every key of a result. */
const perKey = (result, read) =>
	Object.fromEntries(Object.entries(result.keys).map(([code, key]) => [code, read(key)]));

// ===========================
// ======= 2/ Events =========
// ===========================

// Each pair with the events its two keys make, by the metric definitions.
const PAIRS = [
	// Left middle finger: home to top, then top to bottom; left index sideways.
	['de', 4, ['sfb', 'sfb.one_row']],
	['ec', 2, ['sfb', 'sfb.two_rows']],
	['fg', 3, ['sfb', 'sfb.same_row']],
	// The middle finger is longer than the ring one: below it, it is a scissor.
	['dw', 5, ['half_scissors', 'row_jump', 'row_jump.adjacent_one_row', 'roll_out']],
	['cw', 1, ['scissors', 'row_jump', 'row_jump.adjacent_two_rows', 'roll_out']],
	['as', 6, ['pinky_ring', 'roll_in']],
	['ds', 2, ['roll_out']],
	// G is the index's inner column.
	['dg', 3, ['lsb', 'roll_in']],
	['qf', 2, ['row_jump', 'row_jump.index_pinky_one_row', 'roll_in']],
	['ev', 1, ['row_jump', 'row_jump.adjacent_two_rows', 'roll_in']],
	['zd', 1, ['row_jump', 'row_jump.one_apart_one_row', 'roll_in']],
	['dj', 7, []],
	['ll', 1, []]
];
// The keys sharing each event: a skipgram's are the first and the third.
const TRIPLES = [
	['sdf', 4, {}],
	['fjd', 5, { alternation: 'fjd' }],
	['ejd', 3, { alternation: 'ejd', sfs: 'ed' }],
	['sfd', 2, { redirect: 'sfd' }],
	['sda', 3, { redirect: 'sda', redirect_bad: 'sda' }],
	['fds', 1, {}]
];
const EVENTS = {
	chars: { a: 1, ' ': 1 },
	// The space is in no pair metric: its pair and its triple count nowhere.
	bigrams: { ...Object.fromEntries(PAIRS), 'a ': 90 },
	trigrams: { ...Object.fromEntries(TRIPLES), 'a s': 90 }
};
const BIGRAMS = sum(PAIRS.map(([, n]) => n));
const TRIGRAMS = sum(TRIPLES.map(([, n]) => n));

/** code → % of the bigrams that raise an event and hold the key. */
function pairShares(event) {
	const out = {};
	for (const [pair, n, events] of PAIRS)
		if (events.includes(event))
			for (const char of pair) out[CODE_OF[char]] = (out[CODE_OF[char]] || 0) + (100 * n) / BIGRAMS;
	return out;
}

/** code → % of the trigrams that raise an event with the key. */
function tripleShares(event) {
	const out = {};
	for (const [, n, events] of TRIPLES)
		for (const char of events[event] || '')
			out[CODE_OF[char]] = (out[CODE_OF[char]] || 0) + (100 * n) / TRIGRAMS;
	return out;
}

/** The shares divided by the keys that make one event. */
const shared = (shares, keys) =>
	Object.fromEntries(Object.entries(shares).map(([code, value]) => [code, value / keys]));

check('each event is shared between its keys, over the right n-grams', () => {
	const result = measure(EVENTS);
	const sfb = pairShares('sfb');
	// Worked once by hand: E makes « de » and « ec », 6 of the 38 pairs.
	assert.equal(BIGRAMS, 38);
	assertNear(sfb.KeyE, 600 / 38, 'by hand');
	for (const event of ['sfb', 'lsb', 'scissors', 'half_scissors', 'pinky_ring', 'row_jump'])
		assertPerKey(
			perKey(result, (key) => key.cost[event]),
			shared(pairShares(event), PAIR),
			event
		);
	assertPerKey(
		perKey(result, (key) => key.cost.sfs),
		shared(tripleShares('sfs'), PAIR),
		'sfs'
	);
	for (const event of ['redirect', 'redirect_bad'])
		assertPerKey(
			perKey(result, (key) => key.cost[event]),
			shared(tripleShares(event), TRIPLE),
			event
		);
	for (const gain of ['roll_in', 'roll_out'])
		assertPerKey(
			perKey(result, (key) => key.gain[gain]),
			shared(pairShares(gain), PAIR),
			gain
		);
	assertPerKey(
		perKey(result, (key) => key.gain.alternation),
		shared(tripleShares('alternation'), TRIPLE),
		'alternation'
	);
});

check('the shares a key takes part in are not divided, both scissors together', () => {
	const result = measure(EVENTS);
	for (const event of ['sfb', 'lsb'])
		assertPerKey(
			perKey(result, (key) => key[event]),
			pairShares(event),
			event
		);
	for (const event of ['sfs', 'redirect'])
		assertPerKey(
			perKey(result, (key) => key[event]),
			tripleShares(event),
			event
		);
	// « dw » 5 and « cw » 1 of the 38 pairs.
	assertPerKey(
		perKey(result, (key) => key.scissors),
		{ KeyD: 500 / 38, KeyC: 100 / 38, KeyW: 600 / 38 },
		'scissors'
	);
});

check('each grade of a graded event is shared the same way', () => {
	const result = measure(EVENTS);
	const cells = {
		sfb: ['same_row', 'one_row', 'two_rows'],
		row_jump: ['adjacent', 'one_apart', 'index_pinky'].flatMap((fingers) =>
			['one_row', 'two_rows'].map((rows) => `${fingers}_${rows}`)
		)
	};
	for (const [metric, names] of Object.entries(cells)) {
		assert.deepEqual(Object.keys(result.keys.KeyA.grades[metric]), names);
		for (const name of names)
			assertPerKey(
				perKey(result, (key) => key.grades[metric][name]),
				shared(pairShares(`${metric}.${name}`), PAIR),
				`${metric} ${name}`
			);
	}
	assert.deepEqual(Object.keys(result.keys.KeyA.grades), ['sfb', 'row_jump']);
});

// ===========================
// ======= 3/ Loads ==========
// ===========================

// 20 characters, 21 presses: « Q » holds the right Shift. 18 are no thumb's.
const LOADS = { chars: { d: 8, e: 4, q: 1, Q: 1, ']': 2, ' ': 3, l: 1 }, bigrams: {} };
const PRESSED = 18;

check('presses, travel and loads go to the keys that take them', () => {
	const result = measure(LOADS);
	const presses = { KeyD: 8, KeyE: 4, KeyQ: 2, ShiftRight: 1, BracketRight: 2, Space: 3, KeyL: 1 };
	assertPerKey(
		perKey(result, (key) => key.presses),
		Object.fromEntries(Object.entries(presses).map(([code, n]) => [code, (100 * n) / 21])),
		'presses'
	);
	// From each finger's home key: E and Q one row up; the bracket two columns
	// and one row away; the wide Shift pressed at its near end, 1.75 columns
	// and one row away on this board.
	assertPerKey(
		perKey(result, (key) => key.cost.distance),
		{
			KeyE: (4 * UNIT_MM) / 20,
			KeyQ: (2 * UNIT_MM) / 20,
			BracketRight: (2 * UNIT_MM * Math.hypot(2, 1)) / 20,
			ShiftRight: (UNIT_MM * Math.hypot(1.75, 1)) / 20
		},
		'distance'
	);
	// Both pinkies' keys, over the presses of the fingers alone.
	assertPerKey(
		perKey(result, (key) => key.cost.pinky_load),
		{ KeyQ: 200 / PRESSED, ShiftRight: 100 / PRESSED, BracketRight: 200 / PRESSED },
		'pinky load'
	);
	assertPerKey(
		perKey(result, (key) => key.cost.outer_column),
		{ BracketRight: 200 / PRESSED },
		'outer column'
	);
});

check('the imbalance goes to the fingers above their ideal load, by presses', () => {
	const idealLoad = { lp: 0, lr: 0, lm: 30, li: 30, ri: 20, rm: 10, rr: 10, rp: 0 };
	const result = measure(LOADS, { idealLoad });
	// The middle finger carries 12 of 18, 36.67 points above its 30: D takes
	// 8/12 of them. The left pinky 2 of 18 and the right one 3, above 0. The
	// ring finger's 1 of 18 is below its 10: it takes nothing.
	const middle = (100 * 12) / PRESSED - 30;
	assertPerKey(
		perKey(result, (key) => key.cost.finger_imbalance),
		{
			KeyD: (middle * 8) / 12,
			KeyE: (middle * 4) / 12,
			KeyQ: 200 / PRESSED,
			BracketRight: 200 / PRESSED,
			ShiftRight: 100 / PRESSED
		},
		'imbalance'
	);
	assertNear(
		sum(Object.values(perKey(result, (key) => key.cost.finger_imbalance))),
		result.metrics.finger_imbalance,
		'the parts add up'
	);
});

check('a key of the outer column given to a thumb is no finger load', () => {
	const profile = { fingers: { BracketRight: 'rt' } };
	const result = measure(LOADS, { profile });
	assert.equal(result.keys.BracketRight.finger, 'thumb');
	assert.equal(result.keys.BracketRight.cost.outer_column, 0);
	assert.equal(result.metrics.outer_column, 0);
});

check('a corpus the layout cannot type costs no key anything', () => {
	const result = measure({ chars: { '¤': 4 }, bigrams: { '¤¤': 3 } });
	for (const [code, key] of Object.entries(result.keys)) {
		assert.equal(key.presses, 0, code);
		assert.deepEqual([...new Set(Object.values(key.cost))], [0], code);
		assert.deepEqual([...new Set(Object.values(key.gain))], [0], code);
		assert.deepEqual(key.worst.sfb, [], code);
	}
});

check('each key names the type of its finger', () => {
	const { keys } = measure(LOADS);
	const typeOf = (codes) => codes.split(' ').map((code) => keys[code].finger);
	assert.deepEqual(typeOf('KeyA KeyS KeyD KeyF Space'), [
		'pinky',
		'ring',
		'middle',
		'index',
		'thumb'
	]);
	assert.deepEqual(typeOf('Semicolon KeyL KeyK KeyJ AltRight'), [
		'pinky',
		'ring',
		'middle',
		'index',
		'thumb'
	]);
});

// ================================
// ======= 4/ Worst groups ========
// ================================

/** An analysis of pairs and trigrams, every event's groups counted. */
const grouped = (bigrams, trigrams = {}) =>
	measure({ chars: { a: 1 }, bigrams, trigrams }, { keyGroups: true });

/** Asserts a key's groups of one event: the other keys, and % of the n-grams. */
function assertWorst(result, char, event, expected) {
	const actual = result.keys[CODE_OF[char]].worst[event];
	const others = expected.map(([characters]) => Array.from(characters, (c) => CODE_OF[c]));
	assert.deepEqual(
		actual.map(([codes]) => codes),
		others,
		`${char} ${event}`
	);
	expected.forEach(([, share], i) => assertNear(actual[i][1], share, `${char} ${event} ${i}`));
}

check('a key keeps its three heaviest pairs, whatever order the text has them in', () => {
	// Every pair on the left index; « rf » and « fr » are one group of 6.
	const pairs = { fg: 3, bf: 1, fr: 2, ft: 5, fv: 7, rf: 4 };
	const expected = [
		['v', 700 / 22],
		['r', 600 / 22],
		['t', 500 / 22]
	];
	assertWorst(grouped(pairs), 'f', 'sfb', expected);
	assertWorst(grouped(Object.fromEntries(Object.entries(pairs).reverse())), 'f', 'sfb', expected);
	assertWorst(grouped(pairs), 'g', 'sfb', [['f', 300 / 22]]);
	assertWorst(grouped(pairs), 'd', 'sfb', []);
});

check('equally heavy groups are listed in board order', () => {
	// The board lists R and T before F, and V after it.
	for (const pairs of [
		{ fv: 2, ft: 2, fr: 2 },
		{ fr: 2, ft: 2, fv: 2 }
	])
		assertWorst(grouped(pairs), 'f', 'sfb', [
			['r', 100 / 3],
			['t', 100 / 3],
			['v', 100 / 3]
		]);
});

check('a fourth group no heavier than the lightest kept stays out', () => {
	assertWorst(grouped({ fv: 3, fb: 2, ft: 2, fr: 2 }), 'f', 'sfb', [
		['v', 300 / 9],
		['t', 200 / 9],
		['b', 200 / 9]
	]);
});

check('a redirect names its two other keys, in board order, over the trigrams', () => {
	const result = grouped({ as: 50 }, { sda: 3, sfd: 1 });
	assertWorst(result, 's', 'redirect', [
		['ad', 75],
		['df', 25]
	]);
	assertWorst(result, 'a', 'redirect', [['sd', 75]]);
	assertWorst(result, 'd', 'redirect_bad', [['as', 75]]);
	assertWorst(result, 's', 'pinky_ring', [['a', 100]]);
});

check('a key pressed twice in a redirect lists it once', () => {
	const result = grouped({}, { sds: 3, sda: 1 });
	assertWorst(result, 's', 'redirect', [
		['d', 75],
		['ad', 25]
	]);
	assertWorst(result, 'd', 'redirect', [
		['ss', 75],
		['as', 25]
	]);
	// S takes two of the three parts of « sds » and one of « sda ».
	assertNear(result.keys.KeyS.cost.redirect, (2 * 75 + 25) / TRIPLE, 'S');
});

check('only the same-finger pairs are listed unless every group is asked', () => {
	const ngrams = { chars: { a: 1 }, bigrams: { as: 1, fg: 1 }, trigrams: { sda: 1 } };
	const plain = measure(ngrams).keys.KeyS.worst;
	assert.deepEqual(Object.keys(plain), engine.KEY_EVENTS);
	assert.deepEqual(plain.pinky_ring, []);
	assert.deepEqual(plain.redirect, []);
	assert.deepEqual(measure(ngrams).keys.KeyF.worst.sfb, [[['KeyG'], 50]]);
});
