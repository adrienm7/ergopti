// packages/analysis/analyzer/tests/common/unit/measure/report.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Measures On Texts Worked By Hand
 * DESCRIPTION:
 * What measure() and analyse() report beside the event counts, on texts of a
 * few keys whose values are worked out in the comments: the edges a random
 * text never meets (an empty text, one word, a text typed by one hand), the
 * options and their refusals, and what the result says of the layout.
 *
 * WHAT IS CHECKED:
 * 1. Texts too short for a share read 0, never a division by zero.
 * 2. hand_run and its links on one word, on a text one hand types whole, and
 *    beyond the scale's last length, by the default and by an edited scale.
 * 3. The options: keyboard, profile, format, ideal load, shortcuts, typing
 *    and access weights, each measured or refused.
 * 4. The result's description of the layout, its missing keys and characters.
 * 5. typing.cost, the weights times the metrics of the path typed.
 * 6. Characters typed several at once, by a second way, by a repeat key.
 * 7. analyse() is measure() with QWERTY's basis and the score.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: report');
const { engine: E, data } = loadAnalysis();

const TOLERANCE = 1e-9;
const KEY_UNIT = 19.05;

/** Asserts that a number is another one, to TOLERANCE. */
function near(actual, expected, what) {
	const gap = Math.abs(actual - expected);
	assert.ok(
		gap <= TOLERANCE * Math.max(1, Math.abs(expected)),
		`${what}: ${actual} != ${expected}`
	);
}

/**
 * A layout input.
 * @param {object} keys - Code → its base character or its four cells.
 * @param {object} [more] - Other fields of the input.
 */
function layoutOf(keys, more = {}) {
	const rows = {};
	for (const [code, cells] of Object.entries(keys))
		rows[code] = Array.isArray(cells) ? cells : [cells, null, null, null];
	return { id: 'hand', rows, ...more };
}

// The home row and its neighbours on their usual keys.
const HOME = layoutOf({
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyJ: 'j',
	KeyK: 'k',
	KeyL: 'l',
	KeyE: 'e',
	Space: ' '
});
const measure = (layout, text, options) => E.measure(layout, E.ngramsFromText(text), options);

// ==================================
// ======= 1/ Texts too short =======
// ==================================

check('an empty text has no share of anything', () => {
	const { metrics, parts, hands, fingers, fingerDistance, trigramClasses, coverage } = measure(
		HOME,
		''
	);
	// Everything read from the text is 0, but the gap to the ideal load: half
	// the sum of the ideal shares themselves, 100 / 2.
	const fromLayout = [
		'char_coverage',
		'direct_digits',
		'shortcut_left',
		'distinct_chars',
		'coverage_bonus',
		'simplicity'
	];
	for (const [id, value] of Object.entries(metrics))
		if (!fromLayout.includes(id)) assert.equal(value, id === 'finger_imbalance' ? 50 : 0, id);
	assert.deepEqual(parts.sfb, { same_row: 0, one_row: 0, two_rows: 0 });
	assert.deepEqual(parts.distance, { pinky: 0, ring: 0, middle: 0, index: 0, thumb: 0 });
	assert.deepEqual(parts.hand_run, { start: 0, carry: 0, keystrokes: 1 });
	assert.deepEqual(hands, { left: 0, right: 0 });
	for (const [id, value] of Object.entries(fingers)) assert.equal(value, 0, id);
	for (const [id, value] of Object.entries(fingerDistance)) assert.equal(value, 0, id);
	for (const [id, value] of Object.entries(trigramClasses)) assert.equal(value, 0, id);
	assert.deepEqual(coverage.unsupportedChars, {});
	assert.equal(coverage.typed + coverage.presses + coverage.bigrams + coverage.trigrams, 0);
});

check('a text the layout cannot type at all', () => {
	const { metrics, coverage, typing } = measure(HOME, 'zz');
	assert.equal(metrics.unsupported, 100);
	assert.equal(metrics.distance, 0);
	assert.equal(typing.changed, 0);
	assert.deepEqual(coverage.unsupportedChars, { z: 2 });
	assert.equal(coverage.unsupported, 2);
});

check('one pair has no trigram: only the SFB travel counts', () => {
	// « ed »: E to D, one row down and a quarter key right on the ISO board,
	// the middle finger's factor 1, over one bigram.
	const { metrics } = measure(HOME, 'ed');
	assert.equal(metrics.sfb, 100);
	assert.equal(metrics.sfs, 0);
	near(metrics.sfb_distance, 100 * Math.hypot(0.25, 1) * KEY_UNIT, 'sfb_distance');
});

check('a skipgram without an SFB costs half its travel', () => {
	// « eje »: no SFB, and E to E is the same key; « ejd » skips from E to D.
	assert.equal(measure(HOME, 'eje').metrics.sfs, 0);
	assert.equal(measure(HOME, 'eje').metrics.sfb_distance, 0);
	const { metrics } = measure(HOME, 'ejd');
	assert.equal(metrics.sfs, 100);
	near(metrics.sfb_distance, 0.5 * 100 * Math.hypot(0.25, 1) * KEY_UNIT, 'sfb_distance');
});

// =================================
// ======= 2/ Same-hand runs =======
// =================================

check('a run of two keys: the start comes from the bigram', () => {
	// « as » has no trigram; its one pair stays on the hand, so the only run is
	// two keys long and weighs length_2 (1 by default, so 0 %).
	const two = measure(HOME, 'as');
	assert.deepEqual(two.parts.hand_run, { start: 1, carry: 0, keystrokes: 2 });
	near(two.metrics.hand_run, 0, 'default');
	const graded = measure(HOME, 'as', { grades: { hand_run: { length_2: 3 } } });
	near(graded.metrics.hand_run, 100 * (3 - 1), 'length_2 of 3');
	// Two lines of one pair each: one of the two pairs stays on the hand.
	const words = measure(HOME, 'aj\nas');
	assert.deepEqual(words.parts.hand_run, { start: 0.5, carry: 0, keystrokes: 3 });
});

check('a text one hand types whole is one run as long as the text', () => {
	// The default scale: 1, 1, 2, 3, 4, 5 for one to six keys, then 1 more per key.
	const words = { asd: 2, asdf: 3, asdfs: 4, asdfsa: 5, asdfsad: 6, asdfsadf: 7 };
	for (const [word, multiplier] of Object.entries(words)) {
		const { metrics, parts } = measure(HOME, word);
		assert.equal(parts.hand_run.carry, 1, word);
		assert.equal(parts.hand_run.keystrokes, word.length, word);
		near(metrics.hand_run, 100 * (multiplier - 1), word);
	}
	const steep = { hand_run: { growth: 10 } };
	near(measure(HOME, 'asdfsadf', { grades: steep }).metrics.hand_run, 100 * (5 + 2 * 10 - 1), '8');
});

check('the space ends a run', () => {
	// « as df » has three triples. Two do not begin with a pair of one hand, s
	// space d and space d f, and the second then starts a run (1 of 2). One
	// does, a s space, and the space stops it (0 of 1).
	const { parts } = measure(HOME, 'as df');
	assert.deepEqual(parts.hand_run, { start: 0.5, carry: 0, keystrokes: 5 });
});

// ===========================
// ======= 3/ Options ========
// ===========================

check('the keyboard is iso unless another is named', () => {
	assert.equal(measure(HOME, 'ed').keyboard, 'iso');
	const ortho = measure(HOME, 'ed', { keyboard: 'ortho' });
	assert.equal(ortho.keyboard, 'ortho');
	// Without the row stagger, E is right above D.
	near(ortho.metrics.sfb_distance, 100 * KEY_UNIT, 'ortho');
	assert.throws(() => measure(HOME, 'ed', { keyboard: 'none' }), {
		message: 'layout_analysis: unknown keyboard none'
	});
});

check('a profile moves a key to another finger', () => {
	assert.equal(measure(HOME, 'ed').profile, null);
	const profile = { id: 'mine', fingers: { KeyE: 'lr' } };
	const result = measure(HOME, 'ed', { profile });
	assert.equal(result.profile.id, 'mine');
	assert.equal(result.metrics.sfb, 0);
	assert.equal(result.metrics.roll_in, 100);
	assert.equal(result.fingers.lr, 50);
});

check('the ideal load is the one given', () => {
	// « a »: the left pinky types everything.
	const load = { lp: 10, lr: 10, lm: 10, li: 20, ri: 20, rm: 10, rr: 10, rp: 10 };
	const result = measure(HOME, 'a', { idealLoad: load });
	assert.deepEqual(result.idealLoad, load);
	near(result.metrics.finger_imbalance, (100 - 10 + 90) / 2, 'finger_imbalance');
	assert.notEqual(result.idealLoad, load);
	assert.deepEqual(measure(HOME, 'a').idealLoad, data.model.ideal_finger_load);
});

check('compact_fit reads the format and the form factors given', () => {
	// « 1 » on the number row: only a form factor with that row types it.
	const digits = layoutOf({ KeyA: 'a', Digit1: '1', Numpad1: null });
	const weights = { 40: 1, iso_60_to_100: 3, ansi_60_to_100: 0, '3x10': 0 };
	near(measure(digits, 'a1', { formWeights: weights }).metrics.compact_fit, 87.5, 'weights');
	near(
		measure(digits, 'a1', { format: '60', formWeights: weights }).metrics.compact_fit,
		87.5,
		'format'
	);
	assert.throws(() => measure(digits, 'a1', { format: 'none' }), /none/);
});

check('the shortcuts given are measured', () => {
	const table = E.defaultShortcuts();
	for (const letter of Object.keys(table.letters)) table.letters[letter] = 0;
	table.letters.a = 6;
	table.letters.k = 2;
	for (const code of Object.keys(table.ease)) table.ease[code] = 0;
	table.ease.KeyA = 0.5;
	// a: 6 × 0.5; k is on the right hand: 3 of 8.
	near(measure(HOME, 'a', { shortcuts: table }).metrics.shortcut_left, (100 * 3) / 8, 'edited');
	// The model's: Σ usefulness × ease of the letters typed on the left hand.
	const { shortcut_letters: letters, shortcut_key_ease: ease } = data.model;
	const got = [...'asdf'].map((c) => letters[c] * ease[`Key${c.toUpperCase()}`]);
	const all = Object.values(letters).reduce((sum, n) => sum + n, 0);
	const total = got.reduce((sum, n) => sum + n, 0) + letters.e * ease.KeyE;
	near(measure(HOME, 'a').metrics.shortcut_left, (100 * total) / all, 'model');
});

check('the typing mode is best or fixed', () => {
	assert.equal(measure(HOME, 'a').typing.mode, 'best');
	assert.equal(measure(HOME, 'a', { typing: 'best' }).typing.mode, 'best');
	assert.equal(measure(HOME, 'a', { typing: 'fixed' }).typing.mode, 'fixed');
	assert.throws(() => measure(HOME, 'a', { typing: 'fast' }), {
		message: 'layout_analysis: unknown typing fast'
	});
});

check('the access weights: the defaults, those given, and the refused ones', () => {
	const { modifier_usage, altgr_usage, dead_key_usage } = data.weights;
	const defaults = { modifier_usage, altgr_usage, dead_key_usage };
	assert.deepEqual(E.accessWeights(), defaults);
	assert.deepEqual(E.accessWeights({ sfb: 9 }), defaults);
	assert.deepEqual(E.accessWeights({ altgr_usage: 0, sfb: 9 }), { ...defaults, altgr_usage: 0 });
	assert.deepEqual(measure(HOME, 'a', { weights: { dead_key_usage: 7 } }).typing.access, {
		...defaults,
		dead_key_usage: 7
	});
	for (const bad of [-1, Number.POSITIVE_INFINITY, Number.NaN])
		assert.throws(() => E.accessWeights({ dead_key_usage: bad }), {
			message: 'layout_analysis: weight of dead_key_usage must be a finite number >= 0'
		});
});

// ================================
// ======= 4/ The layout =======
// ================================

check('the result names the layout', () => {
	const about = {
		name: 'By hand',
		origin: 'library',
		source: 'a source',
		authors: ['Someone'],
		url: 'https://example.org',
		language: 'fr'
	};
	assert.deepEqual(measure(layoutOf({ KeyA: 'a' }, about), 'a').layout, { id: 'hand', ...about });
});

check('missing keys and characters', () => {
	// A Corne has no number row: the digits' keys are missing, sorted; a key
	// with no character is not.
	const layout = layoutOf({
		KeyA: 'a',
		Digit2: '2',
		Digit1: '1',
		Digit3: [null, null, null, null]
	});
	const { coverage, incomplete } = measure(layout, 'a1', { keyboard: 'corne' });
	assert.deepEqual(coverage.missingKeys, ['Digit1', 'Digit2']);
	assert.deepEqual(coverage.unsupportedChars, { 1: 1 });
	assert.equal(incomplete, true);
	assert.deepEqual(measure(layout, 'a1').coverage.missingKeys, []);
	const required = [...data.model.required_characters];
	assert.deepEqual(
		coverage.missingRequired,
		required.filter((c) => c !== 'a')
	);
});

check('a layout with every required character is complete, a substitute does not count', () => {
	const own = loadAnalysis({
		change(d) {
			d.model.required_characters = 'a-–';
		}
	}).engine;
	const typed = { KeyA: 'a', Minus: '-' };
	const text = own.ngramsFromText('a');
	// « – » is typed as its plain form « - », which is not a way of its own.
	const lacking = own.measure(layoutOf(typed), text);
	assert.deepEqual(lacking.coverage.missingRequired, ['–']);
	assert.equal(lacking.incomplete, true);
	const whole = own.measure(layoutOf({ ...typed, Equal: '–' }), text);
	assert.deepEqual(whole.coverage.missingRequired, []);
	assert.equal(whole.incomplete, false);
});

// =============================
// ======= 5/ typing.cost ======
// =============================

check('typing.cost is the weights times the metrics of the path', () => {
	// Every character is one key and none is a space, so the shares of the key
	// n-grams are those of the corpus. Rows, scissors, pinky and ring, lateral
	// and outer keys, both hands, AltGr, Shift and a dead key's absence.
	const layout = layoutOf({
		KeyQ: 'q',
		KeyA: ['a', 'A', null, null],
		KeyZ: 'z',
		KeyS: 's',
		KeyX: 'x',
		KeyE: ['e', null, '€', null],
		KeyC: 'c',
		KeyF: 'f',
		KeyG: 'g',
		KeyJ: 'j',
		KeyL: 'l',
		KeyP: 'p',
		BracketRight: ']'
	});
	const text = 'qzasxecgfae€jpl]As xqcesafgjl'.replace(' ', '') + 'cqexzsaegj]lpAcfsza';
	const { metrics: m, parts, typing } = measure(layout, text);
	const { weights: w, grades } = data;
	const factor = (metric, table) =>
		Object.entries(parts[metric]).reduce((sum, [cell, share]) => sum + share * table(cell), 0);
	const rowJump = (cell) => {
		const rows = cell.endsWith('_two_rows') ? 'two_rows' : 'one_row';
		return grades.row_jump[cell.slice(0, -rows.length - 1)] * grades.row_jump[rows];
	};
	const lost =
		w.sfb * factor('sfb', (cell) => grades.sfb[cell]) +
		w.row_jump * factor('row_jump', rowJump) +
		w.distance * factor('distance', (type) => grades.distance[type]);
	const penalties = [
		'sfb_distance',
		'lsb',
		'scissors',
		'half_scissors',
		'pinky_ring',
		'sfs',
		'redirect',
		'redirect_bad'
	];
	const rewards = ['roll_in', 'roll_out', 'roll3_in', 'roll3_out', 'alternation'];
	const sum = (ids) => ids.reduce((points, id) => points + w[id] * m[id], 0);
	// The presses' metrics are read per character here, not per press.
	const chars = [...text];
	const count = (set) => (100 * chars.filter((c) => set.includes(c)).length) / chars.length;
	// Shift for A is the right pinky's, AltGr a thumb's.
	const pinky = count('qazp]A') + count('A');
	const access = w.modifier_usage * count('A€') + w.altgr_usage * count('€');
	const presses =
		w.pinky_load * pinky + w.outer_column * count(']') - w.home_row * count('aAsfgjl');
	near(typing.cost, lost + sum(penalties) - sum(rewards) + presses + access, 'cost');
	const dear = measure(layout, text, { weights: { altgr_usage: 50 } }).typing.cost;
	near(dear - typing.cost, (50 - w.altgr_usage) * count('€'), 'the AltGr weight given');
});

// ================================
// ======= 6/ Several ways =======
// ================================

check('a chord counts the characters it types', () => {
	// « ou » on Shift+AltGr+F, whose own keys would be an SFB.
	const layout = layoutOf({
		KeyA: 'a',
		KeyJ: 'o',
		KeyU: 'u',
		KeyF: [null, null, null, 'ou']
	});
	const { coverage, metrics, typing } = measure(layout, 'aou', {
		weights: { modifier_usage: 0, altgr_usage: 0 }
	});
	assert.equal(coverage.typed, 3);
	near(metrics.modifier_usage, (100 * 2) / 3, 'modifier_usage');
	near(metrics.altgr_usage, (100 * 2) / 3, 'altgr_usage');
	near(typing.changed, (100 * 2) / 3, 'changed');
	assert.deepEqual(typing.chords, { ou: 1 });
	// a, F, ShiftRight and AltGr.
	assert.equal(coverage.presses, 4);
	const n = E.keyNgrams(
		layoutOf({ KeyA: 'a', KeyF: ['ou', null, null, null], KeyD: [null, 'éa', null, null] }),
		E.ngramsFromText('aou\néa')
	);
	// The chords' characters are typed by no key of their own.
	assert.equal(n.chars, 5);
	assert.equal(n.modifiers, 2);
	assert.equal(
		n.presses.reduce((sum, count) => sum + count, 0),
		4
	);
});

check('a dead key that types a text counts each of its characters', () => {
	const layout = layoutOf(
		{ KeyA: 'a', KeyF: [{ dead: 'x' }, null, null, null] },
		{ dead: { x: { a: 'éù' } } }
	);
	assert.equal(measure(layout, 'éù').metrics.dead_key_usage, 100);
	const n = E.keyNgrams(layout, E.ngramsFromText('éù'));
	assert.equal(n.dead, 2);
	assert.equal(n.chars, 2);
});

check('a second way chosen in context is reported', () => {
	// « e » on E and on K: after « d » the second one breaks the SFB.
	const layout = layoutOf({ KeyD: 'd', KeyE: 'e', KeyI: 'e' });
	const best = measure(layout, 'de');
	assert.equal(best.metrics.sfb, 0);
	assert.equal(best.typing.changed, 50);
	assert.equal(best.typing.alternatives, 1);
	assert.deepEqual(best.typing.paths, {
		e: [{ kind: 'direct', steps: [['KeyI', 'base']], count: 1 }]
	});
	const fixed = measure(layout, 'de', { typing: 'fixed' });
	assert.equal(fixed.metrics.sfb, 100);
	assert.equal(fixed.typing.changed, 0);
	assert.equal(fixed.typing.alternatives, 0);
	assert.deepEqual(fixed.typing.chords, {});
});

check('a repeat key is counted in context_key_usage', () => {
	// « pp » on the right pinky, the repeat key on F: the second p.
	const layout = layoutOf(
		{ KeyP: 'p', KeyF: [null, null, null, null] },
		{ context: { KeyF: [{ repeat: 1 }, null, null, null] } }
	);
	const { metrics } = measure(layout, 'pp');
	assert.equal(metrics.context_key_usage, 50);
	assert.equal(metrics.repeat, 0);
	assert.equal(metrics.hand_change, 100);
	assert.equal(measure(layout, 'pp', { typing: 'fixed' }).metrics.context_key_usage, 0);
});

// ============================
// ======= 7/ analyse() =======
// ============================

check('analyse() is measure() with the basis and the score', () => {
	const ngrams = E.ngramsFromText('sad jade asks\nfalse');
	const options = {
		keyboard: 'ansi',
		weights: { sfb: 1 },
		floors: { sfs: 2 },
		grades: { sfb: { one_row: 3 } }
	};
	const { score, referenceBasis, ...rest } = E.analyse(HOME, ngrams, options);
	assert.deepEqual(rest, E.measure(HOME, ngrams, options));
	const qwerty = data.layouts.find((layout) => layout.id === data.model.reference_layout);
	const basis = E.measure(qwerty, ngrams, options);
	assert.deepEqual(referenceBasis, {
		id: data.model.reference_layout,
		metrics: basis.metrics,
		parts: basis.parts
	});
	assert.deepEqual(
		score,
		E.score({ ...rest, referenceBasis }, options.weights, options.floors, options.grades)
	);
	assert.notEqual(score.total, E.analyse(HOME, ngrams, { keyboard: 'ansi' }).score.total);
	assert.equal(E.analyse(HOME, ngrams).keyboard, 'iso');
});
