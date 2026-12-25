// packages/analysis/analyzer/tests/common/unit/reports/movements.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Movement Table Gate
 * DESCRIPTION:
 * movementTable() gives each pair class as a share of the adjacent pairs and of
 * the skipgrams, plus the trigram rhythm; movementBetter() says which way is
 * better for each class.
 *
 * WHAT IS CHECKED:
 * 1. Direction of every class, and the refusal of another id.
 * 2. Pair, skipgram and rhythm shares worked by hand on a QWERTY subset.
 * 3. Thumb keys: no row change, excluded from « noThumbs » rhythm.
 * 4. Every pair and triple of six keys against an oracle written from the
 *    finger, hand and row of each key.
 * 5. A rhythm does not depend on what the board measured before.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { near, layoutOf, tables } = require('../lib/analysis_reports_fixtures.cjs');

const { engine } = loadAnalysis();
const check = createChecks('reports: movements');

// ==================================
// ======= 1/ Directions ============
// ==================================

check('movementBetter: every class has its documented direction', () => {
	const expected = {
		sfb: 'lower',
		repeat: 'none',
		lsb: 'lower',
		scissors: 'lower',
		half_scissors: 'lower',
		pinky_ring: 'lower',
		row_jump: 'lower',
		roll_in: 'higher',
		roll_out: 'higher',
		hand_change: 'none',
		row_change: 'none',
		row_change_concordant: 'none',
		row_change_discordant: 'lower',
		alternation: 'higher',
		alternation_sfs: 'lower',
		roll3_in: 'higher',
		roll3_out: 'higher',
		redirect: 'lower',
		redirect_sfs: 'lower',
		redirect_bad: 'lower',
		redirect_bad_sfs: 'lower'
	};
	const ids = engine.MOVEMENT_CLASSES.concat(engine.MOVEMENT_EXTRA, engine.RHYTHM_CLASSES);
	assert.deepEqual(ids.slice().sort(), Object.keys(expected).sort());
	for (const id of ids) assert.equal(engine.movementBetter(id), expected[id], id);
});

check('movementBetter: an id that is no class is refused, a metric one too', () => {
	for (const id of ['sfb_typo', 'sfs', 'distance', 'toString'])
		assert.throws(() => engine.movementBetter(id), {
			message: `layout_analysis: ${id} is not a movement class`
		});
});

// ==================================
// ======= 2/ Hand-worked shares ====
// ==================================

const LAYOUT = layoutOf({
	KeyQ: 'q',
	KeyW: 'w',
	KeyE: 'e',
	KeyR: 'r',
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyC: 'c',
	KeyJ: 'j',
	Space: ' '
});

/** Every class at 0 but the given ones, as shares of `whole`. */
function sharesOf(names, counts, whole) {
	return Object.fromEntries(names.map((name) => [name, (100 * (counts[name] || 0)) / whole]));
}

const PAIR_NAMES = engine.MOVEMENT_CLASSES.concat(engine.MOVEMENT_EXTRA);

check('pairs: shares of every class, the space apart', () => {
	const result = engine.movementTable(
		LAYOUT,
		tables({ rc: 1, ef: 2, fe: 1, cr: 3, sd: 1, rj: 1, rf: 1, 'a ': 3 })
	);
	assert.equal(result.bigrams, 10);
	// rc and cr: scissors; ef and fe: a row apart, the middle on top (concordant).
	assert.deepEqual(
		result.bigram,
		sharesOf(
			PAIR_NAMES,
			{
				sfb: 1,
				scissors: 4,
				row_jump: 7,
				roll_in: 6,
				roll_out: 2,
				hand_change: 1,
				row_change: 7,
				row_change_concordant: 3,
				row_change_discordant: 4
			},
			10
		)
	);
});

const RHYTHM_CORPUS = tables(
	{},
	{
		rsc: 3,
		fjr: 1,
		asd: 2,
		dsa: 1,
		fdr: 1,
		sdw: 1,
		ajf: 1,
		jfd: 1,
		'af ': 5,
		'a f': 2
	}
);

check('skipgrams: the first and last keys of each trigram', () => {
	const result = engine.movementTable(LAYOUT, RHYTHM_CORPUS);
	// rc(3) f-r(2, one SFB each) a-d(2) d-a(1) s-w(1) a-f(1+2) j-d(1).
	assert.equal(result.skipgrams, 13);
	assert.deepEqual(
		result.skipgram,
		sharesOf(
			PAIR_NAMES,
			{
				sfb: 3,
				scissors: 3,
				row_jump: 3,
				roll_in: 5,
				roll_out: 4,
				hand_change: 1,
				row_change: 3,
				row_change_discordant: 3
			},
			13
		)
	);
	assert.equal(result.bigrams, 0);
	assert.deepEqual(result.bigram, sharesOf(PAIR_NAMES, {}, 1));
});

check('rhythm: trigram classes and their same-finger ends', () => {
	const result = engine.movementTable(LAYOUT, RHYTHM_CORPUS);
	assert.equal(result.trigrams, 11);
	assert.equal(result.trigramsNoThumbs, 11);
	// jfd is a mixed roll: a trigram of no class.
	const expected = sharesOf(
		engine.RHYTHM_CLASSES,
		{
			alternation: 2,
			alternation_sfs: 1,
			roll3_in: 2,
			roll3_out: 1,
			redirect: 5,
			redirect_sfs: 2,
			redirect_bad: 1,
			redirect_bad_sfs: 1
		},
		11
	);
	assert.deepEqual(result.rhythm, { all: expected, noThumbs: expected });
});

check('an empty corpus gives zero shares', () => {
	const result = engine.movementTable(LAYOUT, { chars: {}, bigrams: {} });
	const none = sharesOf(engine.RHYTHM_CLASSES, {}, 1);
	assert.deepEqual(result, {
		bigram: sharesOf(PAIR_NAMES, {}, 1),
		skipgram: sharesOf(PAIR_NAMES, {}, 1),
		bigrams: 0,
		skipgrams: 0,
		rhythm: { all: none, noThumbs: none },
		trigrams: 0,
		trigramsNoThumbs: 0
	});
});

check('keyboard, profile and typing options reach the measure', () => {
	const corpus = tables({ rc: 1 });
	const moved = engine.movementTable(LAYOUT, corpus, { profile: { fingers: { KeyC: 'li' } } });
	assert.equal(moved.bigram.sfb, 100);
	const twice = layoutOf({ KeyR: 'r', KeyF: 'x', KeyJ: 'x' });
	assert.equal(engine.movementTable(twice, tables({ rx: 1 })).bigram.hand_change, 100);
	assert.equal(engine.movementTable(twice, tables({ rx: 1 }), { typing: 'fixed' }).bigram.sfb, 100);
	const outer = layoutOf({ IntlBackslash: 'x', KeyA: 'a' });
	assert.equal(engine.movementTable(outer, tables({ xa: 1 })).bigrams, 1);
	assert.equal(engine.movementTable(outer, tables({ xa: 1 }), { keyboard: 'ansi' }).bigrams, 0);
});

// ==================================
// ======= 3/ Thumb keys ============
// ==================================

// The ErgoDox's left thumb key types « z » here.
const THUMB = layoutOf({ NonConvert: 'z', KeyF: 'f', KeyJ: 'j', KeyA: 'a' });

check('a pair with a thumb is no row change', () => {
	const result = engine.movementTable(THUMB, tables({ fz: 1 }), { keyboard: 'ergodox' });
	assert.equal(result.bigrams, 1);
	assert.equal(result.bigram.row_change, 0);
});

check('rhythm without thumbs: any place of a thumb key drops the trigram', () => {
	const result = engine.movementTable(THUMB, tables({}, { fja: 1, zja: 1, jzf: 1, fjz: 1 }), {
		keyboard: 'ergodox'
	});
	assert.equal(result.trigrams, 4);
	assert.equal(result.trigramsNoThumbs, 1);
	assert.equal(result.rhythm.noThumbs.alternation, 100);
	// fja, zja and fjz alternate hands; jzf does not.
	assert.equal(result.rhythm.all.alternation, 75);
});

// ==================================
// ======= 4/ Oracle ================
// ==================================

// Finger (0 pinky to 3 index), hand (0 left) and row of six QWERTY keys.
const KEYS = {
	q: [0, 0, 1],
	e: [2, 0, 1],
	r: [3, 0, 1],
	s: [1, 0, 2],
	f: [3, 0, 2],
	j: [3, 1, 2]
};
const SIX = layoutOf({ KeyQ: 'q', KeyE: 'e', KeyR: 'r', KeyS: 's', KeyF: 'f', KeyJ: 'j' });
const letters = Object.keys(KEYS);
const sameFinger = (a, b) => KEYS[a][0] === KEYS[b][0] && KEYS[a][1] === KEYS[b][1];

check('every pair of six keys: repeat, SFB, hand change and row change', () => {
	const bigrams = {};
	const counts = {};
	let total = 0;
	letters.forEach((a, i) =>
		letters.forEach((b, j) => {
			// A different count per pair: a pair read for another would show.
			const n = 1 + i * 6 + j;
			bigrams[a + b] = n;
			total += n;
			const add = (name) => (counts[name] = (counts[name] || 0) + n);
			if (a === b) add('repeat');
			else if (sameFinger(a, b)) add('sfb');
			else if (KEYS[a][1] !== KEYS[b][1]) add('hand_change');
			else if (KEYS[a][2] !== KEYS[b][2]) add('row_change');
		})
	);
	const result = engine.movementTable(SIX, tables(bigrams));
	assert.equal(result.bigrams, total);
	for (const name of ['repeat', 'sfb', 'hand_change', 'row_change'])
		near(result.bigram[name], (100 * counts[name]) / total, name);
});

check('every triple of six keys: alternation and roll in or out', () => {
	const trigrams = {};
	const counts = { alternation: 0, alternation_sfs: 0, roll3_in: 0, roll3_out: 0 };
	let total = 0;
	let index = 0;
	const triples = letters.flatMap((a) => letters.flatMap((b) => letters.map((c) => [a, b, c])));
	for (const [a, b, c] of triples) {
		const n = ++index;
		trigrams[a + b + c] = n;
		total += n;
		if (sameFinger(a, b) || sameFinger(b, c)) continue;
		const [ka, kb, kc] = [a, b, c].map((k) => KEYS[k]);
		if (ka[1] !== kb[1] && kb[1] !== kc[1]) {
			counts.alternation += n;
			// The same finger at both ends, on two keys.
			if (sameFinger(a, c) && a !== c) counts.alternation_sfs += n;
		} else if (ka[1] === kb[1] && kb[1] === kc[1]) {
			if (ka[0] < kb[0] && kb[0] < kc[0]) counts.roll3_in += n;
			if (ka[0] > kb[0] && kb[0] > kc[0]) counts.roll3_out += n;
		}
	}
	const result = engine.movementTable(SIX, tables({}, trigrams));
	assert.equal(result.trigrams, total);
	for (const [name, n] of Object.entries(counts))
		near(result.rhythm.all[name], (100 * n) / total, name);
});

// ==================================
// ======= 5/ Earlier measures ======
// ==================================

check('rhythm does not depend on what was measured before on the board', () => {
	// One made-up character per letter key of the board.
	const probe = layoutOf({ Space: ' ' });
	const { codes } = engine.layoutKeyboard(probe, 'iso');
	const chars = {};
	codes
		.filter((code) => code.startsWith('Key'))
		.forEach((code, i) => (chars[code] = String.fromCodePoint(0x4e00 + i)));
	const full = layoutOf(chars);
	const letters = Object.values(chars);
	const trigrams = {};
	let n = 0;
	// A third of the triples, with uneven counts: a class read for another shows.
	for (const a of letters)
		for (const b of letters)
			for (const c of letters) if (++n % 3 === 0) trigrams[a + b + c] = 1 + (n % 7);
	const corpus = tables({}, trigrams);
	const expected = loadAnalysis().engine.movementTable(full, corpus);
	engine.windowMetrics(full, tables({}, trigrams), [{ id: 'm', window: 'trigram', query: 'sfs' }]);
	assert.deepEqual(engine.movementTable(full, corpus).rhythm, expected.rhythm);
});
