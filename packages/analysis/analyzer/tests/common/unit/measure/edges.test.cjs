// packages/analysis/analyzer/tests/common/unit/measure/edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Measures At The Edges Of Their Tables
 * DESCRIPTION:
 * What an ordinary corpus never shows of the measures: counts too large or too
 * small for exact sums, more key n-grams than one batch holds, keys pressed by
 * an unusual finger, two held Shifts, and the same counters read by a score
 * session, whose totals must be those of a whole analysis.
 *
 * WHAT IS CHECKED:
 * 1. Asking for the key groups changes no measure, to the last bit, for whole,
 *    fractional and huge counts.
 * 2. Every trigram of more than 65,536 distinct ones is counted.
 * 3. A finger without a travel factor above 0 is refused.
 * 4. A score session's totals, with same-finger travel, and after a trial that
 *    empties an optional key.
 * 5. A space typed by a finger, characters that hold Shift or AltGr twice, or
 *    two modifiers at once.
 * 6. The lists of the values a key has, and what a word is.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { assertNear, createRandom, layoutOf } = require('../lib/analysis_measure_typist.cjs');

const check = createChecks('measure: edges');
const { engine: E } = loadAnalysis();

const FAMILIES = ['chars', 'bigrams', 'trigrams'];
const BASE_LETTERS = 'qwertyuiopasdfghjklzxcvbnm';

/** Every letter on its usual key, its capital on Shift. */
const letterKeys = () =>
	Object.fromEntries(
		Array.from(BASE_LETTERS, (c) => [`Key${c.toUpperCase()}`, [c, c.toUpperCase(), null, null]])
	);

/** N-gram tables with every count changed. */
function changed(ngrams, change) {
	const out = {};
	for (const family of FAMILIES)
		out[family] = Object.fromEntries(
			Object.entries(ngrams[family]).map(([gram, n]) => [gram, change(n)])
		);
	return out;
}

// =========================
// ======= 1/ Sums =========
// =========================

check('asking for the key groups changes no measure, to the last bit', () => {
	const random = createRandom(11);
	// Few keys, each typing two characters: their key trigrams come back often.
	const letters = Array.from('qazerdfcjuikloQAZERDFCJUIKLO');
	let text = '';
	for (let i = 0; i < 1500; i++) text += letters[random(letters.length)];
	const layout = layoutOf(letterKeys());
	const counts = {
		whole: (n) => n,
		fractional: (n) => n + 0.1,
		// Whole counts whose sums no longer are exact integers.
		huge: (n) => Math.round((n * 4e14) / 7)
	};
	for (const [name, change] of Object.entries(counts)) {
		const ngrams = changed(E.ngramsFromText(text), change);
		const { topGroups, keys, ...asked } = E.measure(layout, ngrams, { keyGroups: true });
		const { keys: plainKeys, ...plain } = E.measure(layout, ngrams);
		assert.ok(topGroups.redirect.length > 0, name);
		assert.deepEqual(plain, asked, name);
		for (const code of Object.keys(plainKeys)) {
			assert.deepEqual(plainKeys[code].cost, keys[code].cost, `${name} ${code}`);
			assert.deepEqual(plainKeys[code].gain, keys[code].gain, `${name} ${code}`);
		}
	}
});

check('more distinct key trigrams than a batch holds', () => {
	// 41 characters on 41 keys, each of their 41³ = 68,921 triples once.
	const codes = E.keyboard('iso').codes.slice(0, 41);
	const chars = codes.map((_, i) => String.fromCharCode('a'.charCodeAt(0) + i));
	const trigrams = {};
	for (const a of chars) for (const b of chars) for (const c of chars) trigrams[a + b + c] = 1;
	const layout = layoutOf(Object.fromEntries(codes.map((code, i) => [code, chars[i]])));
	const n = E.keyNgrams(layout, { chars: { a: 1 }, bigrams: {}, trigrams });
	assert.equal(n.trigrams.size, chars.length ** 3);
	assert.equal(
		[...n.trigrams.values()].every((count) => count === 1),
		true
	);
});

// =================================
// ======= 2/ Travel factors =======
// =================================

check('a finger without a travel factor above 0 is refused', () => {
	for (const factor of [undefined, '1', Number.NaN, Number.POSITIVE_INFINITY, 0, -1]) {
		const own = loadAnalysis({
			change(data) {
				data.model.same_finger_factor.lr = factor;
			}
		}).engine;
		assert.throws(() => own.measure(layoutOf({ KeyA: 'a' }), own.ngramsFromText('a')), {
			name: 'Error',
			message: 'layout_analysis: same_finger_factor of lr must be a number > 0'
		});
	}
});

// ==================================
// ======= 3/ A score session =======
// ==================================

check('a session totals what the whole analysis does', () => {
	const ngrams = E.ngramsFromText('edited decks were freed\nmy junk mail unzipped');
	const start = layoutOf({ ...letterKeys(), Tab: 'q', KeyQ: 'ñ', Space: ' ' });
	const session = E.scoreSession(start, ngrams);
	const whole = (layout) => E.analyse(layout, ngrams).score.total;
	assertNear(session.total, whole(start), 'start');
	// E and D swapped with R and F: other same-finger pairs and skipgrams.
	const keys = letterKeys();
	const swapped = { ...start.rows, KeyE: keys.KeyR, KeyR: keys.KeyE, KeyD: keys.KeyF };
	const other = { ...start, rows: { ...swapped, KeyF: keys.KeyD } };
	assertNear(session.trial(other).total, whole(other), 'swap');
	// Tab emptied: the key stays on the session's board, unpressed.
	const emptied = {
		...start,
		rows: { ...start.rows, Tab: [null, null, null, null], KeyQ: keys.KeyQ }
	};
	assertNear(session.trial(emptied).total, whole(emptied), 'Tab emptied');
});

// ===============================
// ======= 4/ Odd presses ========
// ===============================

check('a space typed by a finger ends the same-hand runs all the same', () => {
	// Convert given to the right index: « k k » stays on the right hand, but
	// its middle press is the space.
	const profile = { id: 'finger', fingers: { Convert: 'ri' }, home: {} };
	const layout = layoutOf({ KeyK: 'k', Convert: ' ' });
	const { parts, coverage } = E.measure(layout, E.ngramsFromText('k k'), {
		keyboard: 'corne',
		profile
	});
	assert.deepEqual(parts.hand_run, { start: 0, carry: 0, keystrokes: 3 });
	assert.equal(coverage.bigrams, 0);
});

/** The presses of a text, by code. */
function pressesOf(layout, text) {
	const { presses, board } = E.keyNgrams(layout, E.ngramsFromText(text));
	return Object.fromEntries(
		board.codes.map((code, k) => [code, presses[k]]).filter(([, n]) => n > 0)
	);
}

check('a modifier is pressed for each key it is held for', () => {
	// A dead key on Shift+D, then A on Shift, both of the left hand.
	const shifted = layoutOf(
		{ KeyD: ['d', { dead: 'mark' }, null, null], KeyA: ['a', 'A', null, null] },
		{ dead: { mark: { A: 'Ä' } } }
	);
	assert.deepEqual(pressesOf(shifted, 'Ä'), { KeyD: 1, KeyA: 1, ShiftRight: 2 });
	// The same through AltGr, typed three times.
	const altgr = layoutOf(
		{ KeyD: [null, null, { dead: 'mark' }, null], KeyA: ['a', null, 'æ', null] },
		{ dead: { mark: { æ: 'ǽ' } } }
	);
	assert.deepEqual(pressesOf(altgr, 'ǽǽǽ'), { KeyD: 3, KeyA: 3, AltRight: 6 });
});

check('two modifiers held together are each pressed once', () => {
	const modifier = (label, code) => ({ label, for_left_hand: [code], for_right_hand: [code] });
	const layout = {
		id: 'levels',
		rows: { KeyA: [null, null, null, null, 'α'] },
		levels: [
			{ id: 'base' },
			{ id: 'shift', shift: true },
			{ id: 'altgr', hold: ['third'] },
			{ id: 'shift_altgr', shift: true, hold: ['third'] },
			{ id: 'both', hold: ['third', 'fourth'] }
		],
		modifiers: { third: modifier('3', 'AltRight'), fourth: modifier('4', 'CapsLock') }
	};
	assert.deepEqual(pressesOf(layout, 'αα'), { KeyA: 2, AltRight: 2, CapsLock: 2 });
});

// ==========================
// ======= 5/ Lists =========
// ==========================

check('the values of a key', () => {
	// Every penalty a pair or a triple of keys causes, then the loads.
	const events = E.KEY_EVENTS;
	assert.deepEqual(events, [
		'sfb',
		'sfs',
		'lsb',
		'scissors',
		'half_scissors',
		'pinky_ring',
		'redirect',
		'redirect_bad',
		'row_jump'
	]);
	const loads = ['distance', 'finger_imbalance', 'pinky_load', 'outer_column'];
	assert.deepEqual(E.KEY_COST_METRICS, [...events, ...loads]);
	// Every event is scored: none is shown for information only.
	assert.deepEqual(E.KEY_INFO_METRICS, []);
	assert.deepEqual(E.KEY_GAINS, ['roll_in', 'roll_out', 'alternation']);
	assert.deepEqual(E.KEY_METRICS, ['presses', ...events, ...loads, ...E.KEY_GAINS]);
	assert.deepEqual(E.WORD_EFFORT_METRICS, [...events, 'distance', 'sfb_distance']);
	const { keys } = E.measure(layoutOf({ KeyA: 'a' }), E.ngramsFromText('a'));
	assert.deepEqual(Object.keys(keys.KeyA.cost).sort(), [...E.KEY_COST_METRICS].sort());
});

check('a word is a run of letters and combining marks', () => {
	const accent = 'e\u0301te\u0301';
	assert.deepEqual(E.countWords(`L’homme, l'été ${accent} 12ab3 x-ray`), {
		homme: 1,
		été: 1,
		[accent]: 1,
		ab: 1,
		ray: 1
	});
});
