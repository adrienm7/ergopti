// packages/analysis/analyzer/tests/common/unit/planner/reach.test.cjs

/**
 * ==============================================================================
 * MODULE: What a Changed Character Reaches in the Plan
 * DESCRIPTION:
 * A character two places away weighs on how a character with several ways is
 * typed, by how often it stands there (the layout analysis document, « Ways of
 * typing »). A score session keeps those counts from one trial to the next, so
 * a count taken twice or left behind shows only some trials later. These
 * cases are small enough to work each cost by hand.
 *
 * WHAT IS CHECKED:
 * 1. A count two places after, and two places before, is still taken once
 *    after a neighbour of its pair moved.
 * 2. A character that stands alone, or in a pair at the ends of a line, is
 *    decided again when its own ways or its one neighbour change.
 * 3. Two characters of one key two places away weigh together.
 * 4. Tables cut to their most frequent n-grams, where a triple's pair is
 *    missing or counted fewer times: the triple says how they are typed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createChecks } = require('../lib/layout_analysis_modules.cjs');
const { at, engineOf, layoutOf } = require('../lib/analysis_planner_reference.cjs');

const check = createChecks('planner: reach');
const KEYBOARD = 'ortho';

// ==============================
// ======= 1/ Two places ========
// ==============================

// « x » and « z » are the left index's, with a second way on Shift for the
// other hand; every other character is on a finger of its own.
const NEAR_KEYS = {
	KeyF: 'x',
	KeyP: at(1, 'x'),
	KeyR: 'z',
	KeyO: at(1, 'z'),
	KeyK: 'y'
};

/** How a text's « x » are typed after « u » then « w » moved, each move kept. */
function typedAfterMoves(text) {
	// « xy » four times, once before a « z »: a skipgram on one finger, so
	// « x » on its own key costs 100 × sfs × N / T × 1 / 4 = 75, and Shift 100.
	const engine = engineOf({ sfs: 1 });
	const options = { keyboard: KEYBOARD, weights: { modifier_usage: 1 } };
	const ngrams = engine.ngramsFromText(text);
	const session = engine.scoreSession(
		layoutOf({ ...NEAR_KEYS, KeyA: 'u', KeyJ: 'w' }),
		ngrams,
		options
	);
	session.trial(layoutOf({ ...NEAR_KEYS, KeyS: 'u', KeyJ: 'w' })).commit();
	const moved = session.trial(layoutOf({ ...NEAR_KEYS, KeyS: 'u', KeyL: 'w' }));
	assert.equal(moved.walk, 'context');
	return moved.typing().paths.x;
}

const ALL_ON_ITS_KEY = [{ kind: 'direct', steps: [['KeyF', 'base']], count: 4 }];

check('what stands two places after is counted once, move after move', () => {
	assert.deepEqual(typedAfterMoves('xyz\nuyz\nwxy\nwxy\nwxy'), ALL_ON_ITS_KEY);
});

check('what stands two places before is counted once, move after move', () => {
	assert.deepEqual(typedAfterMoves('zyx\nzyu\nyxw\nyxw\nyxw'), ALL_ON_ITS_KEY);
});

check('two characters of one key two places away weigh together', () => {
	// « z » and « Z » share KeyR: together they stand by two « xy » of four, so
	// « x » costs 100 × 3 × 2 / 4 = 150 on its own key and Shift 100.
	const engine = engineOf({ sfs: 1 });
	const keys = { ...NEAR_KEYS, KeyR: ['z', 'Z', null, null], KeyO: null, KeyJ: 'w' };
	const choice = (text, before, after) =>
		engine
			.typingPlan(layoutOf(keys), engine.ngramsFromText(text), {
				keyboard: KEYBOARD,
				weights: { modifier_usage: 1 }
			})
			.choose(before, 'x', after);
	// 12 characters, 4 triples.
	assert.equal(choice('xyz\nxyZ\nwxy\nwxy', 'w', 'y'), 1);
	assert.equal(choice('zyx\nZyx\nyxw\nyxw', 'y', 'w'), 1);
	assert.equal(choice('xyz\nwxy\nwxy\nwxy', 'w', 'y'), 0);
});

// ==================================
// ======= 2/ Alone and in pairs ====
// ==================================

/** The rows of « x » after one move of a session on lines of one or two characters. */
function rowsAfterMove(weights, text, before, after) {
	const engine = engineOf(weights);
	const session = engine.scoreSession(layoutOf(before), engine.ngramsFromText(text), {
		keyboard: KEYBOARD,
		weights: { modifier_usage: 0.1 }
	});
	const trial = session.trial(layoutOf(after));
	assert.equal(trial.walk, 'context');
	const { paths } = trial.typing();
	// The kept trial scores as a session started on its layout.
	const alone = engine.scoreSession(layoutOf(after), engine.ngramsFromText(text), {
		keyboard: KEYBOARD,
		weights: { modifier_usage: 0.1 }
	});
	assert.ok(Math.abs(trial.total - alone.total) < 1e-9, `${trial.total}, alone ${alone.total}`);
	return paths.x.map(({ steps, count }) => [steps[0][0], count]);
}

check('a pair at both ends of a line is decided again when its neighbour moves', () => {
	const keys = { KeyF: 'x', KeyP: at(1, 'x') };
	// « k » comes to the finger of « x »: an SFB on its own key.
	for (const text of ['kx\nx', 'xk\nx'])
		assert.deepEqual(
			rowsAfterMove({ sfb: 1 }, text, { ...keys, KeyD: 'k' }, { ...keys, KeyR: 'k' }),
			[
				['KeyF', 1],
				['KeyP', 1]
			]
		);
});

// Four lines of one character, then « x »: « q » has three ways, two of them a
// pinky's, and is typed the third; so is « x » on KeyF once KeyR is KeyQ.
const ALONE = { KeyA: 'q', KeyZ: 'q', KeyV: 'q', KeyK: 'k', KeyU: 'u', KeyO: 'w', KeyF: 'x' };

check('a character alone is decided again when its own ways change', () => {
	const moves = [
		[{ KeyR: 'x' }, { KeyQ: 'x' }, 'KeyF'],
		[{ KeyQ: 'x' }, { KeyR: 'x' }, 'KeyR']
	];
	for (const [before, after, typed] of moves)
		assert.deepEqual(
			rowsAfterMove(
				{ pinky_load: 1 },
				'q\nk\nu\nw\nx',
				{ ...ALONE, ...before },
				{ ...ALONE, ...after }
			),
			[[typed, 1]]
		);
});

check('a character no key types at the head of the corpus stays untyped', () => {
	assert.deepEqual(
		rowsAfterMove({ pinky_load: 1 }, '?\nx', { ...ALONE, KeyR: 'x' }, { ...ALONE, KeyQ: 'x' }),
		[['KeyF', 1]]
	);
});

// ==============================
// ======= 3/ Cut tables ========
// ==============================

// « x » on KeyF is an SFB beside « a » (KeyR): it is typed there on KeyP.
const CUT_KEYS = { KeyF: 'x', KeyP: at(1, 'x'), KeyR: 'a', KeyD: 'c', KeyK: 'k' };

/** The presses, key pairs and key triples of a table of counts, by the keys' names. */
function streamOf(ngrams, keys = CUT_KEYS, weights = { sfb: 1 }) {
	const found = engineOf(weights).keyNgrams(layoutOf(keys), ngrams, { keyboard: KEYBOARD });
	const { board, KEY_BASE } = found;
	const name = (code, size) =>
		size === 1
			? board.codes[code]
			: `${name(Math.floor(code / KEY_BASE), size - 1)} ${board.codes[code % KEY_BASE]}`;
	const named = (counts, size) =>
		Object.fromEntries(Array.from(counts, ([code, n]) => [name(code, size), n]));
	return {
		presses: named(
			Array.from(found.presses.entries()).filter(([, n]) => n !== 0),
			1
		),
		pairs: named(found.bigrams, 2),
		triples: named(found.trigrams, 3)
	};
}

check('a triple whose first pair was cut says how the pair is typed', () => {
	assert.deepEqual(
		streamOf({
			chars: { k: 1, a: 2, x: 2, c: 1 },
			bigrams: { xc: 1, ka: 1 },
			trigrams: { axc: 1, kax: 1 }
		}).triples,
		{ 'KeyR KeyP KeyD': 1, 'KeyK KeyR KeyP': 1 }
	);
});

check('a triple whose last pair was cut says how the pair is typed', () => {
	assert.deepEqual(
		streamOf({
			chars: { k: 1, a: 2, x: 2, c: 1 },
			bigrams: { cx: 1, ak: 1 },
			trigrams: { cxa: 1, xak: 1 }
		}).triples,
		{ 'KeyD KeyP KeyR': 1, 'KeyP KeyR KeyK': 1 }
	);
});

check('a character no pair nor middle decides is typed its cheapest way', () => {
	// « xkc » alone, its « xk » cut, then its mirror: no table says how « x »
	// is typed there.
	const chars = { x: 1, k: 1, c: 1 };
	assert.deepEqual(streamOf({ chars, bigrams: { kc: 1 }, trigrams: { xkc: 1 } }).triples, {
		'KeyF KeyK KeyD': 1
	});
	assert.deepEqual(streamOf({ chars, bigrams: { ck: 1 }, trigrams: { ckx: 1 } }).triples, {
		'KeyD KeyK KeyF': 1
	});
});

check('a pair cut from the tables is decided again with its triple', () => {
	// « ? », which no key types, heads the corpus; « ax » is missing. « c »
	// comes to the finger of « x », which then goes to KeyP.
	const keys = { KeyF: 'x', KeyP: at(1, 'x'), KeyJ: 'a' };
	const ngrams = {
		chars: { '?': 1, a: 1, x: 1, c: 1 },
		bigrams: { xc: 1 },
		trigrams: { axc: 1 }
	};
	const options = { keyboard: KEYBOARD, weights: { modifier_usage: 0.1 } };
	const engine = engineOf({ sfb: 1 });
	const session = engine.scoreSession(layoutOf({ ...keys, KeyK: 'c' }), ngrams, options);
	const trial = session.trial(layoutOf({ ...keys, KeyR: 'c' }));
	assert.equal(trial.walk, 'context');
	assert.deepEqual(trial.typing().paths.x, [
		{ kind: 'shift', steps: [['KeyP', 'shift']], count: 1 }
	]);
});

check('a triple whose pair was cut gives its third character no weight', () => {
	// « x » beside « a » is an SFB of 100 or more on KeyF; « z » on KeyR would
	// add a skipgram, but no « xy » is counted to weigh it by.
	const keys = { ...CUT_KEYS, KeyR: ['a', 'z', null, null], KeyK: 'y' };
	const weights = { sfb: 1, sfs: 1 };
	const after = streamOf(
		{
			chars: { a: 1, x: 2, y: 2, z: 1 },
			bigrams: { ax: 1, yz: 1 },
			trigrams: { axy: 1, xyz: 1 }
		},
		keys,
		weights
	);
	assert.equal(after.triples['KeyR KeyP KeyK'], 1);
	const before = streamOf(
		{
			chars: { a: 1, x: 2, y: 2, z: 1 },
			bigrams: { xa: 1, zy: 1 },
			trigrams: { yxa: 1, zyx: 1 }
		},
		keys,
		weights
	);
	assert.equal(before.triples['KeyK KeyP KeyR'], 1);
});

check('more triples than their pair leave no occurrence at its edge', () => {
	// « a » beside « c » is an SFB (KeyR and KeyF): « a » is typed on KeyP there,
	// and on KeyR at an edge. Three triples for one pair: nothing at an edge.
	const keys = { KeyR: 'a', KeyP: at(1, 'a'), KeyF: 'c', KeyK: 'k' };
	const first = streamOf(
		{ chars: { k: 3, a: 3, c: 3 }, bigrams: { ka: 1, ac: 3 }, trigrams: { kac: 3 } },
		keys
	);
	assert.deepEqual(first.pairs, { 'KeyK KeyP': 1, 'KeyP KeyF': 3 });
	assert.deepEqual([first.presses.KeyP, first.presses.KeyR], [3, undefined]);
	const last = streamOf(
		{ chars: { k: 3, a: 3, c: 3 }, bigrams: { ak: 1, ca: 3 }, trigrams: { cak: 3 } },
		keys
	);
	assert.deepEqual(last.pairs, { 'KeyP KeyK': 1, 'KeyF KeyP': 3 });
	assert.deepEqual([last.presses.KeyP, last.presses.KeyR], [3, undefined]);
	// Nor alone, when the character itself is counted fewer times: the triples
	// and pairs say how often it is typed. Alone « a » is typed on KeyP too when
	// KeyR is a dearer Shift.
	const fewer = streamOf(
		{ chars: { k: 3, a: 1, c: 3 }, bigrams: { ka: 3, ac: 3 }, trigrams: { kac: 3 } },
		{ KeyQ: 'a', KeyT: 'a', KeyF: 'c', KeyK: 'k' },
		{ pinky_load: 1 }
	);
	assert.equal(fewer.presses.KeyT, 3);
});
