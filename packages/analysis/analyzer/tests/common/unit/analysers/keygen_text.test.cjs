// packages/analysis/analyzer/tests/common/unit/analysers/keygen_text.test.cjs

/**
 * ==============================================================================
 * MODULE: keygen's Text, Length And Four-Key Runs
 * DESCRIPTION:
 * What keygen reads of a corpus and of a layout as documented: its
 * own character set, one key per character, the length it divides by, and the
 * same-hand and alternating runs of four keys estimated from the trigrams.
 *
 * WHAT IS CHECKED:
 * 1. Runs of four keys: counted key by key on a text without branches, and
 *    each end drawn independently given the middle pair on a branching table.
 * 2. The length: every character, line break and tab, or one break per cut.
 * 3. Characters outside keygen's set, or without a key, cost nothing.
 * 4. A character on two keys takes the last key of the last layer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { closeWithin, randomText } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: keygen_text');
const { engine, scores } = loadAnalysis();

const close = closeWithin(1e-12);

// ===============================
// ======= 1/ The layout =========
// ===============================

const LEFT = { q: 'KeyQ', w: 'KeyW', e: 'KeyE', a: 'KeyA', s: 'KeyS', d: 'KeyD', f: 'KeyF' };
const RIGHT = { u: 'KeyU', i: 'KeyI', j: 'KeyJ', k: 'KeyK', l: 'KeyL', ';': 'Semicolon' };
const ROWS = {};
for (const [char, code] of Object.entries({ ...LEFT, ...RIGHT }))
	ROWS[code] = [char, null, null, null];
const LAYOUT = { id: 'keygen_text', rows: ROWS };

const scoreTables = (tables, layout = LAYOUT, options = undefined) =>
	scores.score('keygen', layout, tables, options);
const scoreText = (text, layout = LAYOUT) => scoreTables(engine.ngramsFromText(text), layout);

/** L, R or null for a character without a key. */
const handOf = (char) => (char in LEFT ? 'L' : char in RIGHT ? 'R' : null);

// ====================================
// ======= 2/ Runs of four keys =======
// ====================================

/** The runs of four on one hand and on alternating hands of the lines. */
function fourKeyRuns(lines) {
	const runs = { same: 0, alternating: 0 };
	for (const line of lines) {
		const hands = Array.from(line, handOf).join('');
		for (let i = 0; i + 4 <= hands.length; i++) {
			const four = hands.slice(i, i + 4);
			if (four === 'LLLL' || four === 'RRRR') runs.same += 1;
			if (four === 'LRLR' || four === 'RLRL') runs.alternating += 1;
		}
	}
	return runs;
}

check('runs of four keys cost half a point each on a text without branches', () => {
	// No pair of characters comes back with another neighbour, so the trigrams
	// give the runs of four exactly. Repeated lines repeat their runs.
	const lines = ['asdfewq', 'jkl;ui', 'ajsk', 'ldisu', 'ajsk', 'ajsk', 'sjue'];
	const runs = fourKeyRuns(lines);
	// asdfewq has 4, jkl;ui has 3; ajsk three times, ldisu has 2.
	assert.deepEqual(runs, { same: 7, alternating: 5 });
	const text = lines.join('\n');
	const { parts } = scoreText(text);
	close(parts.same_hand, (0.5 * runs.same) / text.length, 'same hand');
	close(parts.alternating_hand, (0.5 * runs.alternating) / text.length, 'alternating hand');
});

check('on a branching table the two ends are independent given the middle pair', () => {
	// « jk » 8 times: a right hand before it 6 times out of 8 (u 2, l 4) and
	// after it 4 times out of 8 (i 4), so 8 · 6/8 · 4/8 = 3 runs on one hand.
	// « aj » 5 times: a right hand before it once (k), a left one after it
	// twice (s): 5 · 1/5 · 2/5 = 0.4 alternating run.
	const { parts } = scoreTables({
		chars: { '#': 1 },
		bigrams: { jk: 8, aj: 5 },
		trigrams: { ujk: 2, ljk: 4, ajk: 2, jki: 4, jka: 4, kaj: 1, saj: 4, ajs: 2, ajl: 3 },
		breaks: { chars: {}, bigrams: {} }
	});
	close(parts.same_hand, 0.5 * 3, 'same hand');
	close(parts.alternating_hand, 0.5 * 0.4, 'alternating hand');
});

check('every table of trigrams follows the same estimate', () => {
	// A text that branches everywhere, long enough for each pair of hands.
	const text = randomText(Object.keys({ ...LEFT, ...RIGHT }).join('') + '#z', 1500, 7);
	const tables = engine.ngramsFromText(text);
	const expected = { same: 0, alternating: 0 };
	// Expected number of « a b c d »: T(abc) · T(bcd) / B(bc).
	for (const [abc, n] of Object.entries(tables.trigrams))
		for (const [bcd, m] of Object.entries(tables.trigrams)) {
			if (abc.slice(1) !== bcd.slice(0, 2)) continue;
			const share = (n * m) / tables.bigrams[abc.slice(1)];
			const hands = Array.from(abc + bcd[2], handOf).join('');
			if (hands === 'LLLL' || hands === 'RRRR') expected.same += share;
			if (hands === 'LRLR' || hands === 'RLRL') expected.alternating += share;
		}
	const { parts } = scoreTables(tables);
	close(parts.same_hand, (0.5 * expected.same) / text.length, 'same hand');
	close(parts.alternating_hand, (0.5 * expected.alternating) / text.length, 'alternating hand');
});

// =============================
// ======= 3/ The length =======
// =============================

check('the length counts every character, line break and tab', () => {
	// q costs 3 and d nothing. Six characters, three line breaks and a tab.
	const { parts, value } = scoreText('qd\n\nd\tq\nd#');
	assert.equal(parts.base, (2 * 3) / 10);
	// « qd » rolls in from the pinky to the middle.
	assert.equal(parts.roll_in, -0.125 / 10);
	assert.equal(value, parts.base + parts.roll_in);
});

check('a table without its breaks counts one break between two runs', () => {
	// Seven characters in four pairs: three runs, so two breaks at least.
	const tables = { chars: { q: 2, d: 5 }, bigrams: { qd: 2, dd: 2 } };
	assert.equal(scoreTables(tables).parts.base, (2 * 3) / 9);
	// One run: no break.
	assert.equal(scoreTables({ chars: { q: 1, d: 1 }, bigrams: { qd: 1 } }).parts.base, 3 / 2);
	// Counted as a ring, as many pairs as characters: still no break to remove.
	const ring = { chars: { q: 1, d: 1 }, bigrams: { qd: 1, dq: 1 } };
	assert.equal(scoreTables(ring).parts.base, 3 / 2);
});

check('an empty text costs nothing', () => {
	const { parts, value } = scoreText('');
	assert.equal(value, 0);
	assert.deepEqual(parts, {
		base: 0,
		same_finger: 0,
		long_jump_hand: 0,
		long_jump: 0,
		long_jump_consecutive: 0,
		pinky_ring_twist: 0,
		roll_reversal: 0,
		same_hand: 0,
		alternating_hand: 0,
		roll_out: 0,
		roll_in: 0,
		long_jump_sandwich: 0,
		twist: 0
	});
});

// ======================================
// ======= 4/ What keygen can type =======
// ======================================

check('a character outside the set or without a key cuts the runs and costs nothing', () => {
	// « é » has a key but is outside keygen's set; « z » is in it, without a key.
	const layout = { id: 'accent', rows: { ...ROWS, KeyZ: ['é', null, null, null] } };
	for (const gap of ['é', 'z']) {
		// q w e, all on the left hand: with the gap between them, only the keys
		// cost (3 + 1 + 1), and no pair, triple or run of four is made.
		const { parts, value } = scoreText(`q${gap}w${gap}${gap}e`, layout);
		assert.equal(parts.base, 5 / 6, gap);
		assert.equal(value, parts.base, gap);
	}
});

check('a character on two keys takes the last key of the last layer', () => {
	const cost = (rows, char) =>
		scoreTables({ chars: { [char]: 1 }, bigrams: {} }, { id: 'twice', rows }).parts.base;
	// Q costs 3, E 1, K 0, P 3, in keygen's key order Q E P K.
	const e = ['e', null, null, null];
	assert.equal(cost({ KeyK: e, KeyQ: e }, 'e'), 0);
	// Shift is read after the base layer: Q's Shift takes the place of K's base.
	assert.equal(cost({ KeyK: e, KeyQ: [null, 'e', null, null] }, 'e'), 3);
	// AltGr is not read at all.
	assert.equal(cost({ KeyE: e, KeyP: [null, null, 'e', 'e'] }, 'e'), 1);
});

check('only the keys of its own board type', () => {
	// keygen leaves one position of its board without a key (null): a library
	// layout that names a key that way types nothing on it, no more than on a
	// key outside the board.
	const rows = { KeyQ: ['q', null, null, null] };
	for (const stray of ['null', 'F13']) {
		const layout = { id: 'stray', rows: { ...rows, [stray]: ['d', 'q', null, null] } };
		assert.equal(scoreText('qd', layout).value, 3 / 2, stray);
	}
});

check('a key the user model lacks keeps the finger keygen gives it', () => {
	// The Corne has no BracketLeft: under the user's model it stays on keygen's
	// right pinky, beside « p »: a same-finger pair, 5 points.
	const layout = {
		id: 'corne',
		rows: { KeyP: ['p', null, null, null], BracketLeft: ['-', null, null, null] }
	};
	const { parts } = scoreTables(engine.ngramsFromText('p-'), layout, {
		keyboard: 'corne',
		fingering: 'custom'
	});
	assert.equal(parts.same_finger, 5 / 2);
});
