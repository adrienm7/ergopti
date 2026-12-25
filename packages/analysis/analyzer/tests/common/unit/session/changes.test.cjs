// packages/analysis/analyzer/tests/common/unit/session/changes.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, One Change At A Time
 * DESCRIPTION:
 * Hand-made changes that a score session could mistake for no change: the same
 * keys with another modifier or a dead key, a rule or a key that only a
 * compact keyboard feels. {analyzer}/layout-analysis.md promises each
 * trial the total of a whole analysis, so each is held to a separate measure
 * of its layout, beside the counts worked out by hand.
 *
 * WHAT IS CHECKED:
 * 1. Sequences: the same keys typed with another level, held key or dead key.
 * 2. Compact keyboards: cells and dead-key rules that move on or off the keys
 *    a small keyboard keeps.
 * 3. Kinds of trial: nothing changed, a choice, repeat keys; how each says it
 *    compiled, walked, and what it changed.
 * 4. Refusals: another board, other levels, the plan of a replaced trial.
 * 5. Options: the session scores with those of an analysis.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear, noWeights } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: changes');
const { engine } = loadAnalysis();

// ===========================
// ======= 1/ Helpers ========
// ===========================

/** A layout from code → its first cells, the other levels empty. */
const layoutOf = (keys, dead = {}, more = {}) => ({
	id: 'change',
	rows: Object.fromEntries(
		Object.entries(keys).map(([code, cells]) => [
			code,
			Array.from({ length: 4 }, (_, level) => (level < cells.length ? cells[level] : null))
		])
	),
	dead,
	...more
});

/** Every weight at 0 but the ones given and one point per unsupported %. */
const weighing = (weights) => ({ ...noWeights(engine), unsupported: 1, ...weights });

const alone = aloneWith(engine);
/** Asserts a total is the one of its layout measured alone. */
const assertAlone = (total, layout, ngrams, options, what) =>
	assertNear(total, alone(layout, ngrams, options), what);

/** A trial from one layout to another, and back once committed, each held to its measure. */
function tried(from, to, ngrams, options, what = 'trial') {
	const session = engine.scoreSession(from, ngrams, options);
	assertAlone(session.total, from, ngrams, options, `${what}, before`);
	const trial = session.trial(to);
	assertAlone(trial.total, to, ngrams, options, what);
	assertAlone(session.total, from, ngrams, options, `${what}, not committed`);
	trial.commit();
	assert.equal(session.total, trial.total);
	const back = session.trial(from);
	assertAlone(back.total, from, ngrams, options, `${what}, back`);
	return trial;
}

// ===========================
// ======= 2/ Sequences ======
// ===========================

check('the same keys behind a dead key are another sequence', () => {
	const ngrams = engine.ngramsFromText('…b…');
	// « … » is three full stops, or the dead key of the same place three times.
	const dots = layoutOf({ KeyA: ['.'], KeyF: ['b'] });
	const chain = layoutOf(
		{ KeyA: [{ dead: 'one' }], KeyF: ['b'] },
		{ one: { 'dead:one': { dead: 'two' } }, two: { 'dead:one': '…' } }
	);
	const options = { weights: weighing({ dead_key_usage: 1 }) };
	const trial = tried(dots, chain, ngrams, options);
	assert.deepEqual([trial.walk, trial.changed], ['stream', 1]);
	// Two characters of three.
	assertNear(trial.total, -200 / 3, 'total');
});

check('the same key on another level is another sequence', () => {
	const ngrams = engine.ngramsFromText('abba');
	const cells = { base: ['a'], shift: [null, 'a'], altgr: [null, null, 'a'] };
	const at = (level) => layoutOf({ KeyA: cells[level], KeyF: ['b'] });
	const options = { weights: weighing({ modifier_usage: 1, altgr_usage: 10 }) };
	const total = (from, to) => {
		const trial = tried(at(from), at(to), ngrams, options);
		assert.equal(trial.changed, 1);
		return Math.round(trial.total);
	};
	// Half of the four characters: 50 points a unit.
	assert.equal(total('base', 'shift'), -50);
	assert.equal(total('shift', 'altgr'), -550);
	assert.equal(total('altgr', 'base'), 0);
});

// A layout with two modifiers of its own, one key each.
const LEVELS = [
	{ id: 'plain' },
	{ id: 'capital', shift: true },
	{ id: 'third', hold: ['mod3'] },
	{ id: 'capital_third', shift: true, hold: ['mod3'] },
	{ id: 'fourth', hold: ['mod4'] }
];
const holding = (label, code) => ({ label, for_left_hand: [code], for_right_hand: [code] });
const MODIFIERS = { mod3: holding('Mod3', 'CapsLock'), mod4: holding('Mod4', 'AltRight') };
const withLevels = (rows, levels = LEVELS, modifiers = MODIFIERS) => ({
	id: 'levels',
	rows,
	levels,
	modifiers
});

check('the same key held with another modifier is another sequence', () => {
	const ngrams = engine.ngramsFromText('abba');
	const at = (cells) => withLevels({ KeyJ: cells, KeyK: ['b', null, null, null, null] });
	// Caps Lock is a left pinky's key, AltGr a thumb's: only the load differs.
	const options = { weights: weighing({ pinky_load: 1 }) };
	const trial = tried(
		at([null, null, 'a', null, null]),
		at([null, null, null, null, 'a']),
		ngrams,
		options
	);
	assert.deepEqual([trial.walk, trial.changed], ['stream', 1]);
	assert.equal(Math.round(trial.total), 0);
});

check('a character typed neither before nor after has not changed', () => {
	const ngrams = engine.ngramsFromText('a¤b¤');
	const trial = tried(
		layoutOf({ KeyA: ['a'], KeyF: ['b'] }),
		layoutOf({ KeyA: ['b'], KeyF: ['a'] }),
		ngrams
	);
	assert.deepEqual([trial.walk, trial.changed], ['stream', 2]);
	const lost = tried(layoutOf({ KeyA: ['a'], KeyF: ['b'] }), layoutOf({ KeyA: ['a'] }), ngrams);
	assert.equal(lost.changed, 1);
});

// ==================================
// ======= 3/ Compact keyboards =====
// ==================================

// The full keyboards keep every key here: only the two small ones move.
const COMPACT = { weights: weighing({ compact_fit: 1 }) };

/** The share of a corpus the smallest keyboards type, as compact_fit's mean has it. */
const compactFit = (layout, ngrams) =>
	engine.measure(layout, ngrams, { keyboard: 'iso', ...COMPACT }).metrics.compact_fit;

check('a cell that leaves the keys a small keyboard keeps is felt', () => {
	const ngrams = engine.ngramsFromText('aab');
	const near = layoutOf({ KeyA: ['a'], KeyF: ['b'] });
	const far = layoutOf({ Digit1: ['a'], KeyF: ['b'] });
	// Two of the four form factors lack the digits: they type « b » alone.
	assertNear(compactFit(far, ngrams), (2 * 100 + 2 * (100 / 3)) / 4, 'by hand');
	tried(near, far, ngrams, COMPACT, 'off');
	tried(
		layoutOf({ KeyA: ['a'], Digit1: ['b'] }),
		layoutOf({ KeyA: ['b'], Digit1: ['a'] }),
		ngrams,
		COMPACT
	);
});

check('each small keyboard is asked for the keys it has', () => {
	// Quote is on the 40 % keyboard, not on the 3 × 10 one.
	const ngrams = engine.ngramsFromText('aabccc');
	const at = (a, b, c) => layoutOf({ KeyA: a, Quote: b, Digit1: c });
	const cells = [['a'], ['b'], ['c']];
	const orders = [
		[0, 1, 2],
		[1, 0, 2],
		[2, 1, 0],
		[0, 2, 1],
		[1, 2, 0]
	].map((order) => at(...order.map((i) => cells[i])));
	// Each order from the first one, then back.
	for (const to of orders.slice(1)) tried(orders[0], to, ngrams, COMPACT, JSON.stringify(to.rows));
});

check('two characters are not the text they make', () => {
	const ngrams = engine.ngramsFromText('a b s a');
	const apart = layoutOf({ KeyA: ['a'], KeyS: ['b'], KeyF: [' '] });
	const text = layoutOf({ KeyA: ['asb'], KeyF: [' '] });
	tried(apart, text, ngrams, COMPACT);
});

check('a dead key is not the character of its name, on either side', () => {
	const ngrams = engine.ngramsFromText('ax xa');
	const sign = layoutOf({ KeyA: ['a'], KeyS: ['x'] }, { x: { ' ': '^' } });
	const dead = layoutOf({ KeyA: ['a'], KeyS: [{ dead: 'x' }] }, { x: { ' ': '^' } });
	tried(sign, dead, ngrams, COMPACT, 'cell');
	// The same for what a rule gives.
	const cells = { KeyA: ['a'], KeyS: [{ dead: 'k' }] };
	tried(
		layoutOf(cells, { k: { a: 'x' } }),
		layoutOf(cells, { k: { a: { dead: 'x' } } }),
		ngrams,
		COMPACT,
		'rule'
	);
});

check('a key added or taken off, on levels of any length, is felt', () => {
	const ngrams = engine.ngramsFromText('abab');
	const one = layoutOf({ KeyA: ['a'] });
	const two = layoutOf({ KeyA: ['a'], KeyF: [null, null, null, 'b'] });
	assert.equal(tried(one, two, ngrams, COMPACT, 'added').changed, 1);
	assert.equal(tried(two, one, ngrams, COMPACT, 'removed').changed, 1);
	// An empty key, or one the board does not have, changes nothing.
	const idle = layoutOf({ KeyA: ['a'], KeyF: [], Unknown: ['b'] });
	const trial = tried(one, idle, ngrams, COMPACT, 'idle');
	assert.deepEqual([trial.changed, trial.compile], [0, 'none']);
});

check('a dead-key rule that changes alone is felt on the small keyboards', () => {
	const ngrams = engine.ngramsFromText('éa1é');
	const cells = { KeyA: ['a'], KeyS: [{ dead: 'k' }], Digit1: ['1'], KeyD: ['d'] };
	const tables = [
		{ k: { a: 'é' } },
		{ k: { 1: 'é' } },
		{ k: { a: 'è' } },
		{ k: { 1: 'è', a: 'é' } },
		{ k: { a: { dead: 'é' } } },
		{ j: { a: 'é' } },
		{ k: {} },
		{},
		{ k: { d: 'è' }, j: { a: 'é' } }
	];
	// Each table from the first one, then back.
	const [from, ...others] = tables;
	for (const to of others)
		tried(layoutOf(cells, from), layoutOf(cells, to), ngrams, COMPACT, JSON.stringify(to));
});

check('a second dead key whose rules come and go is felt', () => {
	const ngrams = engine.ngramsFromText('éa');
	const cells = { KeyA: ['a'], KeyS: [{ dead: 'k' }], KeyD: [{ dead: 'j' }] };
	const one = layoutOf(cells, { k: { a: 'è' } });
	const two = layoutOf(cells, { k: { a: 'è' }, j: { a: 'é' } });
	tried(one, two, ngrams, COMPACT, 'state added');
	tried(two, one, ngrams, COMPACT, 'state removed');
});

// =================================
// ======= 4/ Kinds of trial =======
// =================================

check('a trial equal to the current layout compiles and changes nothing', () => {
	const ngrams = engine.ngramsFromText('abba ab');
	const make = () => layoutOf({ KeyA: ['a'], KeyF: ['b'], KeyG: ['b'] });
	const session = engine.scoreSession(make(), ngrams);
	const trial = session.trial(make());
	assert.deepEqual([trial.compile, trial.walk, trial.changed], ['none', 'context', 0]);
	assert.equal(trial.total, session.total);
});

check('texts kept as they were are walked no more, and say so', () => {
	// « ab » saves a press; no character has two ways.
	const ngrams = engine.ngramsFromText('ab cab ¤');
	const at = (cells) => layoutOf({ KeyR: ['a'], KeyV: ['b'], KeyJ: ['ab'], ...cells });
	const trial = tried(at({ KeyK: ['c'], KeyL: ['z'] }), at({ KeyK: ['c'], KeyL: ['y'] }), ngrams);
	assert.deepEqual([trial.walk, trial.changed], ['whole', 0]);
	const moved = tried(at({ KeyK: ['c'] }), at({ KeyL: ['c'] }), ngrams);
	assert.deepEqual([moved.walk, moved.changed], ['whole', 1]);
	// The text itself moves, disappears, or gives way to another one.
	const text = tried(
		at({ KeyK: ['c'] }),
		layoutOf({ KeyR: ['a'], KeyV: ['b'], KeyU: ['ab'], KeyK: ['c'] }),
		ngrams
	);
	assert.deepEqual([text.walk, text.changed], ['whole', 1]);
	const gone = tried(
		at({ KeyK: ['c'] }),
		layoutOf({ KeyR: ['a'], KeyV: ['b'], KeyK: ['c'] }),
		ngrams
	);
	assert.deepEqual([gone.walk, gone.changed], ['whole', 1]);
	const come = tried(
		layoutOf({ KeyR: ['a'], KeyV: ['b'], KeyK: ['c'] }),
		at({ KeyK: ['c'] }),
		ngrams
	);
	assert.deepEqual([come.walk, come.changed], ['whole', 1]);
});

check('the fixed typing walks the changed characters though they have choices', () => {
	const ngrams = engine.ngramsFromText('rx ux xr ab');
	const at = (x) => layoutOf({ KeyF: ['x'], [x]: ['x'], KeyR: ['r'], KeyU: ['u'], KeyV: ['ab'] });
	const trial = tried(at('KeyJ'), at('KeyA'), ngrams, { typing: 'fixed' });
	assert.equal(trial.walk, 'stream');
});

check('a layout with a repeat key is compiled and walked whole, both ways', () => {
	const ngrams = engine.ngramsFromText('aabba bb');
	// The letters are far away, the repeat key under the right index.
	const plain = layoutOf({ Digit1: ['a'], Digit0: ['b'], KeyJ: [] });
	const repeat = { ...plain, context: { KeyJ: [{ repeat: 1 }, null, null, null] } };
	for (const [from, to] of [
		[plain, repeat],
		[repeat, plain],
		[repeat, { ...repeat, rows: layoutOf({ Digit1: ['b'], Digit0: ['a'], KeyJ: [] }).rows }]
	]) {
		const trial = tried(from, to, ngrams);
		// Its three corpus characters (the space too) all count as changed.
		assert.deepEqual([trial.compile, trial.walk, trial.changed], ['whole', 'whole', 3]);
	}
	// The repeat key is used: a session that forgot it would type two taps.
	const [with_, without] = [repeat, plain].map((layout) => engine.measure(layout, ngrams));
	assert.ok(with_.metrics.context_key_usage > 0);
	assert.equal(without.metrics.context_key_usage, 0);
	const session = engine.scoreSession(plain, ngrams);
	const trial = session.trial(repeat);
	assert.deepEqual(trial.typing(), {
		paths: with_.typing.paths,
		chords: with_.typing.chords,
		changed: (with_.typing.changed * with_.coverage.typed) / 100,
		alternatives: with_.typing.alternatives
	});
});

// ===========================
// ======= 5/ Refusals =======
// ===========================

check('a layout measured on another board is refused', () => {
	const ngrams = engine.ngramsFromText('ab');
	const session = engine.scoreSession(layoutOf({ KeyA: ['a'] }), ngrams);
	const message = 'layout_analysis: a score session keeps the board it started on';
	// An angle-mod layout moves the bottom row by one finger.
	assert.throws(() => session.trial(layoutOf({ KeyA: ['a'] }, {}, { fingering: 'angle' })), {
		message
	});
});

check('the session keeps the optional keys its first layout types on', () => {
	const ngrams = engine.ngramsFromText('aab');
	const tab = layoutOf({ KeyA: ['a'], Tab: ['b'] });
	const emptied = layoutOf({ KeyA: ['a'], Tab: [] });
	const session = engine.scoreSession(tab, ngrams);
	assertAlone(session.total, tab, ngrams, {}, 'on Tab');
	// The board keeps Tab, which nothing presses: the same measures.
	assertAlone(session.trial(emptied).total, emptied, ngrams, {}, 'off Tab');
	// Started without Tab, the session has no such key: « b » is not typed.
	const without = engine.scoreSession(emptied, ngrams);
	assertNear(without.trial(tab).total, without.total, 'no such key');
});

check('a layout with other levels or modifiers is refused', () => {
	const ngrams = engine.ngramsFromText('ab');
	const rows = { KeyA: ['a', null, null, null, null] };
	const session = engine.scoreSession(withLevels(rows), ngrams);
	const message = 'layout_analysis: a score session keeps the levels it started on';
	const copy = LEVELS.slice();
	assert.throws(() => session.trial(withLevels(rows, copy)), { message });
	assert.throws(() => session.trial(withLevels(rows, LEVELS, { ...MODIFIERS })), { message });
	assert.throws(() => session.trial(layoutOf({ KeyA: ['a'] })), { message });
	assert.equal(session.trial(withLevels(rows)).total, session.total);
});

check('the plan of a trial is refused once a later one replaced it', () => {
	const ngrams = engine.ngramsFromText('rx ux');
	const at = (x) => layoutOf({ KeyF: ['x'], [x]: ['x'], KeyR: ['r'], KeyU: ['u'] });
	const session = engine.scoreSession(at('KeyJ'), ngrams);
	const first = session.trial(at('KeyK'));
	assert.deepEqual(first.typing().paths, engine.measure(at('KeyK'), ngrams).typing.paths);
	const second = session.trial(at('KeyL'));
	assert.throws(() => first.typing(), {
		message: "layout_analysis: a later trial replaced this trial's plan"
	});
	assert.deepEqual(second.typing().paths, engine.measure(at('KeyL'), ngrams).typing.paths);
	// Kept all the same: its layout is scored again.
	first.commit();
	assert.equal(session.total, first.total);
	assert.equal(session.trial(at('KeyK')).changed, 0);
});

// ===========================
// ======= 6/ Options ========
// ===========================

check('a session scores with the options of an analysis', () => {
	const ngrams = engine.ngramsFromText('abcd dcba bade ¤');
	const from = layoutOf({ KeyR: ['a'], KeyV: ['b'], Digit1: ['c'], KeyD: ['d'], KeyW: ['e'] });
	const to = layoutOf({ KeyR: ['c'], KeyV: ['b'], Digit1: ['a'], KeyD: ['e'], KeyW: ['d'] });
	const plain = tried(from, to, ngrams).total;
	const idealLoad = { lp: 0, lr: 0, lm: 0, li: 0, ri: 25, rm: 25, rr: 25, rp: 25 };
	const cases = {
		keyboard: { keyboard: 'ortho' },
		profile: { profile: { fingers: { KeyR: 'lm' } } },
		weights: { weights: { sfb: 50 } },
		floors: { floors: { row_jump: 5 } },
		grades: { grades: { distance: { pinky: 9, ring: 9, middle: 9, index: 9, thumb: 9 } } },
		idealLoad: { idealLoad },
		formWeights: { formWeights: { 40: 1, iso_60_to_100: 0, ansi_60_to_100: 0, '3x10': 0 } }
	};
	for (const [name, options] of Object.entries(cases))
		assert.notEqual(tried(from, to, ngrams, options, name).total, plain, name);
	// A format is refused here when an analysis refuses it.
	assert.throws(() => engine.scoreSession(from, ngrams, { format: 'none' }), {
		message: 'unknown keyboard format none'
	});
	assert.throws(() => engine.scoreSession(from, ngrams, { typing: 'none' }), {
		message: 'layout_analysis: unknown typing none'
	});
});
