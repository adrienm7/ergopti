// packages/analysis/analyzer/tests/common/unit/session/single_moves.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, One Character Moves
 * DESCRIPTION:
 * A session walks again only the n-grams that hold a moved character. These
 * corpora are small tables written by hand, so that one character stands at
 * each place of a bigram or a trigram, beside others that share its
 * neighbours: an n-gram the session forgot leaves its old keys in the total.
 *
 * WHAT IS CHECKED:
 * 1. Every character of a table moved alone, in one way each and in several.
 * 2. The board's first key, alone, doubled and before every other place.
 * 3. A dead-key cell that enters another state on the same key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: single_moves');
const { engine } = loadAnalysis();
const alone = aloneWith(engine);

/** A layout from code → what it types on the base level. */
const layoutOf = (keys, dead = {}) => ({
	id: 'moves',
	rows: Object.fromEntries(
		Object.entries(keys).map(([code, cell]) => [code, [cell, null, null, null]])
	),
	dead
});

/** Asserts a trial from one layout to another gives the target's own total. */
function tried(from, to, ngrams, walk, what) {
	const session = engine.scoreSession(from, ngrams);
	const trial = session.trial(to);
	assert.deepEqual([trial.walk, trial.changed], [walk, 1], what);
	assertNear(trial.total, alone(to, ngrams), what);
	return trial;
}

// Every place of an n-gram holds each character: neighbours in the table share
// their first, their last or their middle character.
const TABLE = {
	chars: { a: 5, b: 4, c: 3, d: 2 },
	bigrams: { ab: 7, ca: 3, cb: 5, dd: 2, ad: 4, bd: 6 },
	trigrams: { abc: 5, cba: 3, cbd: 7, dda: 2, add: 4, dad: 6, bca: 8, bcb: 1, ccc: 9 }
};
const KEYS = { KeyQ: 'a', KeyF: 'b', KeyC: 'c', KeyJ: 'd' };
const FREE = 'KeyT';

// ===========================
// ======= 1/ Moves ==========
// ===========================

/** The layout with one key's character moved to a free key. */
const moved = (code, extra) => {
	const { [code]: char, ...others } = KEYS;
	return layoutOf({ ...others, ...extra, [FREE]: char });
};

check('one way each: a moved character is walked again in every place', () => {
	for (const code of Object.keys(KEYS))
		tried(layoutOf(KEYS), moved(code), TABLE, 'stream', KEYS[code]);
});

check('several ways: a moved character is walked again in every place', () => {
	// « a », then « d », on a second key of the other hand.
	for (const extra of [{ KeyU: 'a' }, { KeyE: 'd' }, { KeyU: 'a', KeyE: 'd' }])
		for (const code of Object.keys(KEYS))
			tried(
				layoutOf({ ...KEYS, ...extra }),
				moved(code, extra),
				TABLE,
				'context',
				`${KEYS[code]}, ${Object.values(extra)}`
			);
});

// ===============================
// ======= 2/ The first key ======
// ===============================

check('the first key of the board is counted as any other', () => {
	assert.equal(engine.keyboard('iso').codes[0], 'Backquote');
	const from = layoutOf({ KeyT: 'a', KeyF: 'b' });
	const to = layoutOf({ Backquote: 'a', KeyF: 'b' });
	for (const text of ['ab', 'aab', 'aba', 'bab', 'aaa', 'baab'])
		tried(from, to, engine.ngramsFromText(text), 'stream', text);
});

// ===============================
// ======= 3/ Dead-key cells =====
// ===============================

check('a dead key that enters another state is felt on the small keyboards', () => {
	const ngrams = engine.ngramsFromText('éaé');
	const dead = { acute: { a: 'é' }, grave: { a: 'è' } };
	const [from, to] = ['acute', 'grave'].map((state) =>
		layoutOf({ KeyA: 'a', KeyS: { dead: state } }, dead)
	);
	const session = engine.scoreSession(from, ngrams);
	assertNear(session.trial(to).total, alone(to, ngrams), 'grave');
});
