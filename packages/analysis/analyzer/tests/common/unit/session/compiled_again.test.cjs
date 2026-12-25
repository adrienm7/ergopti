// packages/analysis/analyzer/tests/common/unit/session/compiled_again.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, Compiled Again Alike
 * DESCRIPTION:
 * A trial compiles again every character its changed rules can reach, even
 * one that ends up typed exactly as before. The session counts and walks the
 * characters whose keys changed, not those that were merely compiled again.
 *
 * WHAT IS CHECKED:
 * 1. The rules of a dead key no cell enters change: the characters they give
 *    are typed as before, so nothing changed, whichever way the trial walks.
 * 2. A dead-key sequence that only gets longer is another sequence, and one
 *    longer than a whole compile follows is typed by no trial either.
 * 3. One key that types another text, and a character also typed by a dead
 *    key closed by the space bar.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: compiled_again');
const { engine } = loadAnalysis();
const alone = aloneWith(engine);

/** A layout from code → its cells on the base, Shift and AltGr levels. */
const layoutOf = (keys, dead) => ({
	id: 'again',
	rows: Object.fromEntries(
		Object.entries(keys).map(([code, [base = null, shift = null, altgr = null]]) => [
			code,
			[base, shift, altgr, null]
		])
	),
	dead
});

/** A trial from one layout to another, held to the target measured alone. */
function tried(from, to, text) {
	const ngrams = engine.ngramsFromText(text);
	const session = engine.scoreSession(from, ngrams);
	assertNear(session.total, alone(from, ngrams), 'before');
	const trial = session.trial(to);
	assertNear(trial.total, alone(to, ngrams), 'trial');
	return trial;
}

// =================================
// ======= 1/ Typed as before ======
// =================================

// No cell enters the dead key: its rules type nothing, before or after.
const UNREACHED = [{ idle: { z: 'c' } }, { idle: { z: 'c', y: 'c' } }];
const LETTERS = { KeyR: ['a'], KeyV: ['b'], KeyK: [null, null, 'c'] };

check('one way each: nothing changed', () => {
	const [before, after] = UNREACHED.map((dead) => layoutOf(LETTERS, dead));
	const trial = tried(before, after, 'abc cab');
	assert.deepEqual([trial.compile, trial.walk, trial.changed], ['incremental', 'stream', 0]);
});

check('several ways: nothing changed', () => {
	const keys = { ...LETTERS, KeyD: ['c'], KeyL: ['c'] };
	const [before, after] = UNREACHED.map((dead) => layoutOf(keys, dead));
	const trial = tried(before, after, 'abc cab');
	assert.deepEqual([trial.compile, trial.walk, trial.changed], ['incremental', 'context', 0]);
});

check('a text typed by one key: nothing changed, the text compiled again or not', () => {
	const keys = { ...LETTERS, KeyJ: ['ab'] };
	const texts = [{ idle: { z: 'ab' } }, { idle: { z: 'ab', y: 'ab' } }];
	for (const rules of [UNREACHED, texts]) {
		const [before, after] = rules.map((dead) => layoutOf(keys, dead));
		const trial = tried(before, after, 'abc cab');
		assert.deepEqual([trial.compile, trial.walk, trial.changed], ['incremental', 'whole', 0]);
	}
});

// =================================
// ======= 2/ A longer chain =======
// =================================

check('one more key after the same ones is another sequence', () => {
	const keys = { KeyA: [{ dead: 'one' }], KeyS: ['s'], KeyU: ['u'] };
	const short = layoutOf(keys, { one: { s: 'é' } });
	const long = layoutOf(keys, { one: { s: { dead: 'two' } }, two: { u: 'é' } });
	for (const [from, to] of [
		[short, long],
		[long, short]
	]) {
		const trial = tried(from, to, 'ésé ué');
		assert.deepEqual([trial.walk, trial.changed], ['stream', 1]);
	}
});

/** Four dead keys in a row, listed last first: « x » is reached at the last pass. */
const CHAIN = {
	// Read before the chain ends: a whole compile never gets to it.
	after: { x: 'y' },
	four: { d: 'x' },
	three: { s: { dead: 'four' } },
	two: { s: { dead: 'three' } },
	one: { s: { dead: 'two' } }
};

check('what a whole compile does not reach in time, a trial does not type', () => {
	const keys = { KeyA: [{ dead: 'one' }], KeyS: ['s'], KeyD: ['d'] };
	const from = layoutOf(keys, CHAIN);
	const to = layoutOf({ ...keys, KeyF: [{ dead: 'after' }] }, CHAIN);
	const trial = tried(from, to, 'xyx sd');
	assert.deepEqual([trial.compiled.ways.has('x'), trial.compiled.ways.has('y')], [true, false]);
	// The same after a layout with a repeat key, which is compiled whole.
	const ngrams = engine.ngramsFromText('xyx sd');
	const repeat = { ...from, context: { KeyJ: [{ repeat: 1 }, null, null, null] } };
	const session = engine.scoreSession(repeat, ngrams);
	session.trial(from).commit();
	const later = session.trial(to);
	// A chain cut at the last pass is compiled whole.
	assert.equal(later.compile, 'whole');
	assert.equal(later.compiled.ways.has('y'), false);
	assertNear(later.total, alone(to, ngrams), 'after a repeat key');
});

// =====================================
// ======= 3/ Texts and accents ========
// =====================================

check('another text on the same key is another way of typing', () => {
	const taps = { KeyR: ['a'], KeyV: ['b'], KeyT: ['c'], KeyB: ['d'] };
	const [from, to] = ['ab', 'cd'].map((text) => layoutOf({ ...taps, KeyJ: [text] }, {}));
	const trial = tried(from, to, 'ab cd ab cd ab');
	assert.deepEqual([trial.walk, trial.changed], ['whole', 1]);
	assert.deepEqual(Object.keys(trial.typing().chords), ['cd']);
});

check('a sign closed by the space bar stays no choice from trial to trial', () => {
	// « b » has a key, a dead-key sequence, and is the dead key's own sign: the
	// last one, closed by the space bar, is no choice.
	const at = (b, a, sign = 'b') =>
		layoutOf(
			{ KeyF: ['a'], [a]: ['a'], [b]: ['b'], KeyQ: [{ dead: 'ring' }], Space: [' '], KeyO: ['o'] },
			{ ring: { ' ': sign, o: 'b' } }
		);
	const ngrams = engine.ngramsFromText('abo bab oab b');
	const layouts = [
		at('KeyR', 'KeyJ'),
		at('KeyT', 'KeyJ'),
		at('KeyT', 'KeyK'),
		at('KeyT', 'KeyK'),
		at('KeyT', 'KeyK', 'z'),
		at('KeyE', 'KeyJ')
	];
	const session = engine.scoreSession(layouts[0], ngrams);
	for (const layout of layouts.slice(1).concat(layouts)) {
		const trial = session.trial(layout);
		assertNear(trial.total, alone(layout, ngrams), 'trial');
		assert.deepEqual(trial.typing().paths, engine.measure(layout, ngrams).typing.paths);
		trial.commit();
	}
});
