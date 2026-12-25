// packages/analysis/analyzer/tests/common/unit/analysers/ergol_statistics.test.cjs

/**
 * ==============================================================================
 * MODULE: Ergo-L Statistics
 * DESCRIPTION:
 * The Ergo-L analyser's classes of key bigrams and trigrams, its corpus filter
 * and its finger load, on corpora of a few n-grams whose keys are read off a
 * QWERTY board by hand.
 *
 * WHAT IS CHECKED:
 * 1. The class of one bigram or trigram at a time: same finger, same key,
 *    lateral stretch, scissor, roll, skipgram, redirect.
 * 2. The shares: untypable characters, dead-key sequences, keys without a
 *    finger, lower case, digits and spaces.
 * 3. Finger and hand load and the unsupported share.
 * 4. The user's fingering, whose thumb keys leave the statistics.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { letterRows, near } = require('../lib/analysis_scores_board.cjs');

const check = createChecks('analysers: ergol_statistics');
const { scores } = loadAnalysis();

const BIGRAM_PARTS = ['sfb', 'skb', 'lsb', 'scissor', 'scissor_extended', 'roll_in', 'roll_out'];
const TRIGRAM_PARTS = ['sfs', 'sks', 'redirect', 'redirect_bad'];
const FINGERS = ['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'];

// ================================
// ======= 1/ A QWERTY board ======
// ================================

const base = (cell) => [cell, null, null, null];
const ROWS = {
	...letterRows(),
	Semicolon: base(';'),
	Comma: base(','),
	Period: base('.'),
	Slash: base('/'),
	Quote: base("'"),
	Equal: base('='),
	Backquote: base('`'),
	// A thumb key: Ergo-L gives it no finger.
	Convert: base('µ')
};

/** The statistics of hand-made tables on QWERTY, or on QWERTY with changes. */
function partsOf({ chars = {}, bigrams = {}, trigrams = {}, rows = {}, dead = {} }, options) {
	const layout = { id: 'statistics', rows: { ...ROWS, ...rows }, dead };
	return scores.score('ergol', layout, { chars, bigrams, trigrams }, options).parts;
}

/** The named parts that are not zero. */
function present(parts, names) {
	return Object.fromEntries(names.filter((name) => parts[name] !== 0).map((n) => [n, parts[n]]));
}

/** Checks the only class (none when undefined) each n-gram is counted in. */
function classes(size, expected, options) {
	const names = size === 2 ? BIGRAM_PARTS : TRIGRAM_PARTS;
	const table = size === 2 ? 'bigrams' : 'trigrams';
	for (const [ngram, name] of Object.entries(expected))
		assert.deepEqual(
			present(partsOf({ [table]: { [ngram]: 1 } }, options), names),
			name ? { [name]: 100 } : {},
			ngram
		);
}

// ===========================
// ======= 2/ Bigrams ========
// ===========================

check('one key twice, one finger on two keys, two hands', () => {
	classes(2, { ff: 'skb', fr: 'sfb', rf: 'sfb', gt: 'sfb', fj: undefined, jd: undefined });
	// Two rows apart and lateral, but on two hands.
	classes(2, { tm: undefined, nw: undefined });
});

check('rolls: toward the index inward, toward the pinky outward', () => {
	classes(2, { sd: 'roll_in', df: 'roll_in', lk: 'roll_in', ds: 'roll_out', jl: 'roll_out' });
	// One row apart is no scissor away from the pinky and ring pair.
	classes(2, { wd: 'roll_in', dw: 'roll_out', ae: 'roll_in', ea: 'roll_out', fe: 'roll_out' });
	classes(2, { qd: 'roll_in', dq: 'roll_out' });
	// Pinky on index, ring on index.
	classes(2, { af: 'roll_in', fa: 'roll_out', ls: undefined, rs: 'roll_out' });
});

check('lateral stretches: the inner index columns and the keys outside the block', () => {
	classes(2, { gd: 'lsb', dg: 'lsb', td: 'lsb', hk: 'lsb', kh: 'lsb', "'k": 'lsb', "k'": 'lsb' });
	classes(2, { bd: 'lsb', yk: 'lsb', nk: 'lsb' });
	// The block's punctuation keys are no stretch.
	classes(2, { ',l': 'roll_out', 'l,': 'roll_in', ';k': 'roll_in', '.j': 'roll_in' });
	classes(2, { '/k': 'roll_in' });
});

check('scissors: two rows apart', () => {
	classes(2, { ec: 'sfb', ex: 'scissor', xe: 'scissor', rx: 'scissor', cr: 'scissor' });
	classes(2, { 'i.': 'scissor', ',o': 'scissor', qc: 'scissor' });
});

check('scissors of the pinky and the ring: one row apart is enough', () => {
	classes(2, { qs: 'scissor', sq: 'scissor', ax: 'scissor', xa: 'scissor' });
	classes(2, { zs: 'scissor', sz: 'scissor', zw: 'scissor', wz: 'scissor' });
	classes(2, { as: 'roll_in', sa: 'roll_out', qw: 'roll_in', wq: 'roll_out' });
});

check('the pinky at home below a ring on the top row is no scissor', () => {
	classes(2, { aw: 'roll_in', wa: 'roll_out', ';o': 'roll_in', 'o;': 'roll_out' });
});

check('extended scissors: a stretch on either key of a scissor', () => {
	classes(2, { tx: 'scissor_extended', xt: 'scissor_extended', yc: undefined });
	classes(2, { 'y,': 'scissor_extended', ',y': 'scissor_extended' });
	// The key left of 1 is one row above Q's row and outside the block.
	classes(2, { '`w': 'scissor_extended', 'w`': 'scissor_extended' });
});

check('a key without a row in the model counts as the lowest row', () => {
	// Row 0 against the ring's top (3) and home (2) rows.
	classes(2, { '=o': 'scissor_extended', 'o=': 'scissor_extended', '=l': 'scissor_extended' });
	// Two rows under the middle finger's home row.
	classes(2, { '=k': 'scissor_extended', '=,': 'lsb' });
});

// ============================
// ======= 3/ Trigrams ========
// ============================

check('skipgrams: the first and last keys on one finger', () => {
	classes(3, { fdf: 'sks', fjf: 'sks', fdr: 'sfs', rjf: 'sfs', frf: 'sks' });
});

check('redirects: a change of direction in one hand, bad without an index', () => {
	classes(3, { sfd: 'redirect', fsd: 'redirect', dsf: 'redirect', dfs: 'redirect' });
	classes(3, { sad: 'redirect_bad', das: 'redirect_bad', ads: 'redirect_bad' });
	classes(3, { 'l;k': 'redirect_bad', kjl: 'redirect' });
});

check('no redirect in a roll, across hands, or with a finger pressed twice running', () => {
	classes(3, { asd: undefined, dsa: undefined, sdf: undefined });
	// Each hand switch in turn; the fingers alone would change direction.
	classes(3, { sjd: undefined, lfd: undefined, dfl: undefined, sfk: undefined, ksd: undefined });
	classes(3, { edf: undefined, def: undefined, sfg: undefined, fgs: undefined, sfr: undefined });
});

// ===========================
// ======= 4/ Shares =========
// ===========================

check('the shares divide by every key window, those of untypable characters included', () => {
	// 1 same finger, 2 rolls, 1 pair with a character no key types: 4 windows.
	const parts = partsOf({ bigrams: { fr: 1, sd: 2, aß: 1 }, trigrams: { fdf: 3, ßab: 1 } });
	near(parts.sfb, 25, 'sfb');
	near(parts.roll_in, 50, 'roll_in');
	near(parts.sks, 75, 'sks');
	assert.deepEqual(Object.keys(present(parts, BIGRAM_PARTS)), ['sfb', 'roll_in']);
});

check('the bigrams of one class add up', () => {
	const parts = partsOf({ bigrams: { fr: 1, ec: 2, as: 1 } });
	near(parts.sfb, 75, 'sfb');
	near(parts.roll_in, 25, 'roll_in');
});

check('a dead-key sequence brings its own key windows', () => {
	// é = O, E (two hands), so « éa » is O, E, A: a hand change and E to A, an
	// outward roll; « éad » is O, E, A, D: O E A, then E A D, one finger.
	const parts = partsOf({
		rows: { KeyO: base({ dead: 'acute' }) },
		dead: { acute: { e: 'é' } },
		bigrams: { éa: 1 },
		trigrams: { éad: 1 }
	});
	near(parts.roll_out, 50, 'roll_out');
	near(parts.sfs, 50, 'sfs');
});

check('an untypable character takes the whole n-gram out, its typed keys included', () => {
	// é = D, F: a roll of its own, but not beside a character no key types.
	const parts = partsOf({
		rows: { KeyD: base({ dead: 'acute' }) },
		dead: { acute: { f: 'é' } },
		bigrams: { éß: 1 }
	});
	assert.deepEqual(present(parts, BIGRAM_PARTS), {});
});

check('a key without a finger is a window of no class', () => {
	const parts = partsOf({ bigrams: { aµ: 1, µa: 1, sd: 2 }, trigrams: { fµf: 1 } });
	near(parts.roll_in, 50, 'roll_in');
	assert.deepEqual(present(parts, BIGRAM_PARTS.concat(TRIGRAM_PARTS)), { roll_in: parts.roll_in });
});

check('upper case is counted with lower case', () => {
	const parts = partsOf({
		chars: { f: 1, F: 2, j: 1 },
		bigrams: { fr: 1, Fr: 1, FR: 1, sd: 1 }
	});
	near(parts.sfb, 75, 'sfb');
	near(parts.finger_li, 75, 'finger_li');
	near(parts.unsupported, 0, 'unsupported');
});

check('a character whose lower case is two characters is unsupported as a whole', () => {
	// İ lowers to « i » and a combining dot, which no key types together.
	near(partsOf({ chars: { İ: 1, i: 1 } }).unsupported, 50, 'unsupported');
});

check('a character beyond the basic plane stays one character', () => {
	const rows = { KeyR: base('😀') };
	near(partsOf({ rows, chars: { '😀': 1 } }).finger_li, 100, 'finger_li');
	near(partsOf({ rows, bigrams: { 'f😀': 1 } }).sfb, 100, 'sfb');
});

check('digits and spaces are dropped with every n-gram that holds one', () => {
	const rows = { Digit5: base('5'), Space: base(' ') };
	const parts = partsOf({
		rows,
		chars: { f: 1, 5: 7, ' ': 9 },
		bigrams: { fr: 1, f5: 1, '5f': 1, 'f ': 1 },
		trigrams: { fdf: 1, 'f f': 1, f5f: 1 }
	});
	near(parts.finger_li, 100, 'finger_li');
	near(parts.sfb, 100, 'sfb');
	near(parts.sks, 100, 'sks');
	near(parts.unsupported, 0, 'unsupported');
});

// =========================
// ======= 5/ Load =========
// =========================

check(
	'finger load: every press of the typed characters, over the characters and extra keys',
	() => {
		// é = O, E. Presses: a 3 (left pinky), é 2 × 2 (right ring, left middle);
		// ß 1 is not typed but counted: 8 = 6 characters + 2 extra keys.
		const parts = partsOf({
			rows: { KeyO: base({ dead: 'acute' }) },
			dead: { acute: { e: 'é' } },
			chars: { a: 3, é: 2, ß: 1 }
		});
		const expected = { lp: 37.5, lr: 0, lm: 25, li: 0, ri: 0, rm: 0, rr: 25, rp: 0 };
		for (const id of FINGERS) near(parts[`finger_${id}`], expected[id], id);
		near(parts.left_hand, 62.5, 'left_hand');
		near(parts.right_hand, 25, 'right_hand');
		near(parts.unsupported, 100 / 6, 'unsupported');
	}
);

check('a hand sums its four fingers, and the thumbs have no part', () => {
	const parts = partsOf({ chars: { a: 1, s: 2, d: 3, f: 4, j: 5, k: 6, l: 7, ';': 12 } });
	near(parts.left_hand, 25, 'left_hand');
	near(parts.right_hand, 75, 'right_hand');
	assert.deepEqual(
		Object.keys(parts).filter((name) => name.startsWith('finger_')),
		FINGERS.map((id) => `finger_${id}`)
	);
});

check('a key without a finger counts as a press of no finger', () => {
	const parts = partsOf({ chars: { a: 1, µ: 3 } });
	near(parts.left_hand, 25, 'left_hand');
	near(parts.right_hand, 0, 'right_hand');
	near(parts.unsupported, 0, 'unsupported');
});

check('no score, and empty tables measure zero everywhere', () => {
	const layout = { id: 'empty', rows: ROWS };
	const result = scores.score('ergol', layout, { chars: {}, bigrams: {}, trigrams: {} });
	assert.equal(result.value, null);
	assert.equal(Object.keys(result.parts).length, 22);
	for (const [name, value] of Object.entries(result.parts)) assert.equal(value, 0, name);
});

// ====================================
// ======= 6/ The user's fingers ======
// ====================================

check('the custom fingering classes the keys, the official one ignores it', () => {
	const profile = { fingers: { KeyR: 'lm' } };
	classes(2, { fr: 'roll_out', re: 'sfb' }, { fingering: 'custom', profile });
	classes(2, { fr: 'sfb', re: 'roll_out' }, { fingering: 'official', profile });
});

check('a key the custom fingering gives a thumb leaves the statistics', () => {
	const options = { fingering: 'custom', profile: { fingers: { KeyV: 'lt', KeyM: 'rt' } } };
	const parts = partsOf({ chars: { v: 1, m: 1, f: 2 }, bigrams: { fv: 1, jm: 1 } }, options);
	near(parts.finger_li, 50, 'finger_li');
	near(parts.finger_ri, 0, 'finger_ri');
	assert.deepEqual(present(parts, BIGRAM_PARTS), {});
});

check('a press of the space bar has no class, even under a finger', () => {
	// ^ = O, Space; « f^ » is F, O, Space: no window with the space bar counts.
	const parts = partsOf(
		{
			rows: { KeyO: base({ dead: 'hat' }), Space: base(' ') },
			dead: { hat: { ' ': '^' } },
			bigrams: { '^f': 1, sd: 2 }
		},
		{ fingering: 'custom', profile: { fingers: { Space: 'li' } } }
	);
	// 2 windows of ^f, 2 of sd.
	assert.deepEqual(present(parts, BIGRAM_PARTS), { roll_in: 50 });
});
