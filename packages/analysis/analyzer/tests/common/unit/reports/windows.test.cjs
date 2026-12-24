// packages/analysis/analyzer/tests/common/unit/reports/windows.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis User Metrics Gate
 * DESCRIPTION:
 * windowNames() lists what a user metric may name and windowMetrics() gives the
 * share of the key windows (pairs, skipgrams, trigrams) a values query holds for.
 *
 * WHAT IS CHECKED:
 * 1. The names of each kind of window and the refusal of another kind.
 * 2. Every value of a key, pair and trigram on windows worked by hand.
 * 3. Shares, totals, many pairs against an oracle, refusals and options.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { layoutOf, tables } = require('../lib/analysis_reports_fixtures.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: windows');

// ISO key centres in key units: D (4.25, 3), F (5.25, 3), R (5, 2), C (4.75, 4).
const MM = 19.05;
const R_REACH = Math.hypot(0.25, 1) * MM;
const C_REACH = Math.hypot(0.5, 1) * MM;
const R_TO_C = Math.hypot(0.25, 2) * MM;

// ==================================
// ======= 1/ Names =================
// ==================================

const PLACED = (places, names) => places.flatMap((place) => names.map((name) => `${name}${place}`));
const KEY_NUMBERS = ['finger', 'hand', 'row', 'reach'];
const KEY_FLAGS = ['thumb', 'home'];

check('names: a pair and a skipgram take the same names', () => {
	for (const kind of ['bigram', 'skipgram']) {
		const names = engine.windowNames(kind);
		assert.deepEqual(names.numbers, [
			...PLACED([1, 2], KEY_NUMBERS),
			'rows_apart',
			'columns_apart',
			'distance'
		]);
		assert.deepEqual(names.flags, [
			...PLACED([1, 2], KEY_FLAGS),
			'same_finger',
			'same_hand',
			'same_key',
			...engine.TRACE_PAIR_EVENTS
		]);
	}
});

check('names: a trigram has three places and no pair values', () => {
	const names = engine.windowNames('trigram');
	assert.deepEqual(names.numbers, PLACED([1, 2, 3], KEY_NUMBERS));
	assert.deepEqual(names.flags, [
		...PLACED([1, 2, 3], KEY_FLAGS),
		'same_hand',
		...engine.TRACE_TRIPLE_EVENTS
	]);
	assert.deepEqual(engine.WINDOW_KINDS, ['bigram', 'skipgram', 'trigram']);
});

check('names: another kind is refused', () => {
	for (const [kind, shown] of [
		['quadgram', '"quadgram"'],
		[undefined, 'undefined']
	])
		assert.throws(() => engine.windowNames(kind), {
			message: `layout_analysis: ${shown} is not a key window`
		});
});

// ==================================
// ======= 2/ Values ================
// ==================================

const LAYOUT = layoutOf({
	KeyQ: 'q',
	KeyE: 'e',
	KeyR: 'r',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyC: 'c',
	KeyJ: 'j',
	NonConvert: 'z',
	Space: ' '
});

/** Whether each query holds on the one window of a corpus. */
function asserts(window, corpus, expectations, options) {
	for (const [query, expected] of Object.entries(expectations)) {
		const { values, windows } = engine.windowMetrics(
			LAYOUT,
			corpus,
			[{ id: 'm', window, query }],
			options
		);
		assert.equal(windows[window], 1, `${query}: one window`);
		assert.equal(values.m, expected ? 100 : 0, `${window}: ${query}`);
	}
}

check('pair values: keys and movement of r then c', () => {
	asserts('bigram', tables({ rc: 1 }), {
		'finger1 = 1 & finger2 = 2': true,
		'hand1 = 0 & hand2 = 0': true,
		'row1 = -1 & row2 = 1': true,
		[`reach1 > ${R_REACH - 0.001} & reach1 < ${R_REACH + 0.001}`]: true,
		[`reach2 > ${C_REACH - 0.001} & reach2 < ${C_REACH + 0.001}`]: true,
		'thumb1 | thumb2 | home1 | home2': false,
		'rows_apart = 2 & columns_apart = 1': true,
		[`distance > ${R_TO_C - 0.001} & distance < ${R_TO_C + 0.001}`]: true,
		same_hand: true,
		'same_finger | same_key': false,
		'scissors & row_jump & roll_out': true,
		'sfb | lsb | repeat | hand_change | roll_in': false
	});
});

check('pair values: home keys, a repeat, the other hand, an SFB', () => {
	asserts('bigram', tables({ fd: 1 }), {
		'home1 & home2': true,
		'finger1 = 1 & finger2 = 2 & rows_apart = 0 & columns_apart = 1': true,
		'row1 = 0 & reach1 = 0': true
	});
	asserts('bigram', tables({ ff: 1 }), {
		'same_key & same_finger & repeat': true,
		'distance = 0': true,
		sfb: false
	});
	asserts('bigram', tables({ fj: 1 }), {
		'hand2 = 1 & hand_change & columns_apart = 3': true,
		'same_hand | same_finger | same_key': false
	});
	asserts('bigram', tables({ fr: 1 }), {
		'sfb & same_finger': true,
		same_key: false
	});
	asserts('bigram', tables({ qs: 1 }), {
		'finger1 = 4 & finger2 = 3 & pinky_ring': true
	});
});

check('pair values: a thumb key is finger 0', () => {
	asserts(
		'bigram',
		tables({ zf: 1 }),
		{ 'finger1 = 0 & thumb1 & finger2 = 1 & !thumb2': true },
		{ keyboard: 'ergodox' }
	);
});

check('a skipgram takes the first and last keys of a trigram', () => {
	asserts('skipgram', tables({}, { rjc: 1 }), {
		'finger1 = 1 & finger2 = 2 & rows_apart = 2 & scissors': true,
		'hand2 = 1': false
	});
});

check('trigram values: three keys and the events', () => {
	asserts('trigram', tables({}, { fds: 1 }), {
		'finger1 = 1 & finger2 = 2 & finger3 = 3': true,
		'same_hand & roll3_out': true,
		'home1 & home2 & home3 & row3 = 0': true,
		'roll3_in | alternation | redirect | redirect_bad | sfs': false
	});
	asserts('trigram', tables({}, { fjr: 1 }), {
		'hand1 = 0 & hand2 = 1 & hand3 = 0': true,
		'alternation & sfs': true,
		same_hand: false,
		'thumb1 | thumb2 | thumb3': false
	});
	// Two keys of one hand, then the other: not the same hand for all three.
	asserts('trigram', tables({}, { fdj: 1 }), { same_hand: false });
	asserts('trigram', tables({}, { jfd: 1 }), { same_hand: false });
});

// ==================================
// ======= 3/ Shares ================
// ==================================

check('shares are over the windows of their kind, the space apart', () => {
	const result = engine.windowMetrics(
		LAYOUT,
		tables({ fr: 3, fj: 1, 'f ': 9 }, { fjr: 2, 'f j': 3, fdj: 6 }),
		[
			{ id: 'sfb', window: 'bigram', query: 'sfb' },
			{ id: 'skip', window: 'skipgram', query: 'sfb' },
			{ id: 'alt', window: 'trigram', query: 'alternation' }
		]
	);
	// Skipgrams: f>r (2), f>j across the space (3), f>j of fdj (6).
	assert.deepEqual(result.windows, { bigram: 4, skipgram: 11, trigram: 8 });
	assert.equal(result.values.sfb, 75);
	assert.equal(result.values.skip, (100 * 2) / 11);
	assert.equal(result.values.alt, 25);
});

check('no windows give 0, and no metric still counts the windows', () => {
	const result = engine.windowMetrics(LAYOUT, { chars: {}, bigrams: {} }, [
		{ id: 'a', window: 'bigram', query: '' },
		{ id: 'b', window: 'trigram', query: '' }
	]);
	assert.deepEqual(result, {
		values: { a: 0, b: 0 },
		windows: { bigram: 0, skipgram: 0, trigram: 0 }
	});
	assert.deepEqual(engine.windowMetrics(LAYOUT, tables({ fr: 2 }), []), {
		values: {},
		windows: { bigram: 2, skipgram: 0, trigram: 0 }
	});
});

// Finger (1 index to 4 pinky), hand (0 left) and row of five QWERTY keys.
const KEYS = { q: [4, 0, -1], e: [2, 0, -1], r: [1, 0, -1], s: [3, 0, 0], j: [1, 1, 0] };

check('every pair and triple of five keys against the key table', () => {
	const bigrams = {};
	const trigrams = {};
	const letters = Object.keys(KEYS);
	const sums = { pair: 0, pairWhole: 0, triple: 0, tripleWhole: 0 };
	let n = 0;
	for (const a of letters)
		for (const b of letters) {
			bigrams[a + b] = ++n;
			sums.pairWhole += n;
			sums.pair += n * (KEYS[a][0] * 100 + KEYS[b][0] * 10 + KEYS[b][1] === 140 ? 1 : 0);
			for (const c of letters) {
				trigrams[a + b + c] = ++n;
				sums.tripleWhole += n;
				const [x, y, z] = [a, b, c].map((k) => KEYS[k]);
				if (x[0] === 2 && y[0] === 1 && z[2] === 0) sums.triple += n;
			}
		}
	const { values } = engine.windowMetrics(LAYOUT, tables(bigrams, trigrams), [
		{ id: 'pair', window: 'bigram', query: 'finger1 = 1 & finger2 = 4 & hand2 = 0' },
		{ id: 'triple', window: 'trigram', query: 'finger1 = 2 & finger2 = 1 & row3 = 0' }
	]);
	assert.ok(sums.pair > 0 && sums.triple > 0);
	assert.ok(Math.abs(values.pair - (100 * sums.pair) / sums.pairWhole) < 1e-9);
	assert.ok(Math.abs(values.triple - (100 * sums.triple) / sums.tripleWhole) < 1e-9);
});

check('keyboard, profile and typing options reach the measure', () => {
	const sfb = [{ id: 'm', window: 'bigram', query: 'sfb' }];
	const run = (options, layout = LAYOUT, bigrams = { rc: 1 }) =>
		engine.windowMetrics(layout, tables(bigrams), sfb, options).values.m;
	assert.equal(run(), 0);
	assert.equal(run({ profile: { fingers: { KeyC: 'li' } } }), 100);
	const twice = layoutOf({ KeyR: 'r', KeyF: 'x', KeyJ: 'x' });
	assert.equal(run(undefined, twice, { rx: 1 }), 0);
	assert.equal(run({ typing: 'fixed' }, twice, { rx: 1 }), 100);
	const outer = layoutOf({ IntlBackslash: 'x', KeyQ: 'q' });
	const windows = (keyboard) =>
		engine.windowMetrics(outer, tables({ xq: 1 }), sfb, { keyboard }).windows.bigram;
	assert.equal(windows('iso'), 1);
	assert.equal(windows('ansi'), 0);
});

// ==================================
// ======= 4/ Refusals ==============
// ==================================

const metric = (id, window = 'bigram', query = '') => ({ id, window, query });

check('refusals: the list and its ids', () => {
	const many = (n) => Array.from({ length: n }, (_, i) => metric(`m${i}`));
	assert.equal(engine.WINDOW_MAX_METRICS, 12);
	assert.equal(Object.keys(engine.windowMetrics(LAYOUT, tables(), many(12)).values).length, 12);
	for (const metrics of [undefined, {}, 'ab', many(13)])
		assert.throws(() => engine.windowMetrics(LAYOUT, tables(), metrics), {
			message: 'layout_analysis: windowMetrics takes at most 12 metrics'
		});
	for (const metrics of [[null], [{ window: 'bigram' }], [metric(7)], [metric('a'), metric('a')]])
		assert.throws(() => engine.windowMetrics(LAYOUT, tables(), metrics), {
			message: 'layout_analysis: each user metric needs an id of its own'
		});
});

check('refusals: a window or a query that does not read', () => {
	assert.throws(() => engine.windowMetrics(LAYOUT, tables(), [metric('a', 'quad')]), {
		message: 'layout_analysis: "quad" is not a key window'
	});
	// A trigram has no pair value.
	assert.throws(
		() => engine.windowMetrics(LAYOUT, tables(), [metric('a', 'trigram', 'distance > 1')]),
		{ name: 'QueryError', code: 'query_unknown_name', at: 0, token: 'distance' }
	);
});
