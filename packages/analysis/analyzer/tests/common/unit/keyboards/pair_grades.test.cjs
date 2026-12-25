// packages/analysis/analyzer/tests/common/unit/keyboards/pair_grades.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Graded Events Test
 * DESCRIPTION:
 * Which grade each pair of keys falls in, the travel by finger type, and the
 * geometry rules read from the fingers: rows jumped, pinky and ring, scissors
 * (layout-analysis.md, « Metrics » and « Graded costs »). One key pair per
 * text, so a share is 100 or 0.
 *
 * WHAT IS CHECKED:
 * 1. SFB by rows crossed, row jumps by finger distance and rows.
 * 2. Pinky-ring pairs and scissors by the longer finger.
 * 3. The travel by the finger that moves.
 * 4. sfb_distance: the skipgrams at half.
 * 5. A bigram's classes in the pair matrix hold no run counter.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: pair_grades');
const { engine: E, data } = loadAnalysis();
const model = data.model;

// ===========================
// ======= 1/ Helpers ========
// ===========================

// One letter per key, so a text names the keys it presses.
const KEYS = {
	a: 'KeyA',
	q: 'KeyQ',
	z: 'KeyZ',
	s: 'KeyS',
	w: 'KeyW',
	d: 'KeyD',
	e: 'KeyE',
	c: 'KeyC',
	f: 'KeyF',
	g: 'KeyG',
	r: 'KeyR',
	t: 'KeyT',
	v: 'KeyV',
	j: 'KeyJ',
	u: 'KeyU',
	m: 'KeyM',
	k: 'KeyK',
	i: 'KeyI',
	l: 'KeyL',
	o: 'KeyO',
	p: 'KeyP',
	3: 'Digit3',
	4: 'Digit4'
};
const LAYOUT = {
	id: 't',
	rows: Object.fromEntries(
		Object.entries(KEYS).map(([char, code]) => [code, [char, null, null, null]])
	)
};

const measure = (text) => E.measure(LAYOUT, E.ngramsFromText(text));

/** The names of the parts of a metric that are not 0. */
const cells = (parts) => Object.keys(parts).filter((name) => parts[name] !== 0);

// ==================================
// ======= 2/ SFB and row jumps =====
// ==================================

check('a same-finger bigram is graded by the rows it crosses, two at most', () => {
	for (const [pair, cell] of [
		['fg', 'same_row'],
		['fr', 'one_row'],
		['rv', 'two_rows'],
		['4v', 'two_rows']
	]) {
		const result = measure(pair);
		assert.equal(result.metrics.sfb, 100, pair);
		assert.deepStrictEqual(cells(result.parts.sfb), [cell], pair);
		assert.equal(result.parts.sfb[cell], 100, pair);
	}
});

check('a row jump is graded by its fingers and its rows', () => {
	for (const [pair, cell] of [
		['dr', 'adjacent_one_row'],
		['ev', 'adjacent_two_rows'],
		['sr', 'one_apart_one_row'],
		['wv', 'one_apart_two_rows'],
		['ar', 'index_pinky_one_row'],
		['qv', 'index_pinky_two_rows'],
		// Three rows are two or more.
		['3v', 'adjacent_two_rows'],
		['ui', null],
		// The same row and the other hand are no row jump.
		['sd', null],
		['qm', null]
	]) {
		const result = measure(pair);
		assert.equal(result.metrics.row_jump, cell ? 100 : 0, pair);
		assert.deepStrictEqual(cells(result.parts.row_jump), cell ? [cell] : [], pair);
	}
});

// ============================================
// ======= 3/ Pinky, ring and scissors ========
// ============================================

check('a pinky-ring pair is the pinky and the ring finger of one hand', () => {
	for (const [pair, expected] of [
		['as', 100],
		['qs', 100],
		['lp', 100],
		['ad', 0],
		['sd', 0],
		['ss', 0]
	])
		assert.equal(measure(pair).metrics.pinky_ring, expected, pair);
});

check('a scissor bends the longer finger below the shorter one', () => {
	// Lengths: middle > ring > index > pinky. [pair, full, half].
	for (const [pair, full, half] of [
		['ec', 0, 0],
		['qc', 0, 0],
		['wc', 100, 0],
		['cr', 100, 0],
		['er', 0, 0],
		['dr', 0, 100],
		['cw', 100, 0],
		['ew', 0, 0],
		['sq', 0, 100],
		['aw', 0, 0],
		['az', 0, 0],
		['zw', 0, 0],
		['ik', 0, 0],
		['ip', 0, 0],
		['uk', 0, 100],
		['um', 0, 0]
	]) {
		const { metrics } = measure(pair);
		assert.equal(metrics.scissors, full, `${pair} full`);
		assert.equal(metrics.half_scissors, half, `${pair} half`);
	}
});

// ===================================
// ======= 4/ Travel by finger =======
// ===================================

check('the travel is counted by the type of the finger that moves', () => {
	// One key per text: the travel is all that finger type's, per character.
	for (const [char, type] of [
		['q', 'pinky'],
		['w', 'ring'],
		['e', 'middle'],
		['r', 'index'],
		['u', 'index'],
		['i', 'middle'],
		['o', 'ring'],
		['p', 'pinky']
	]) {
		const result = measure(char);
		assert.ok(result.metrics.distance > 0, char);
		assert.deepStrictEqual(cells(result.parts.distance), [type], char);
		assert.ok(Math.abs(result.parts.distance[type] - result.metrics.distance) < 1e-9, char);
	}
});

check("a thumb's travel is the thumb's", () => {
	const layout = { id: 't', rows: { AltRight: ['x', null, null, null] } };
	const thumb = E.analyse(layout, E.ngramsFromText('x'), {
		profile: { fingers: { AltRight: 'rt' }, home: { rt: 'Space' } }
	});
	assert.deepStrictEqual(cells(thumb.parts.distance), ['thumb']);
});

// ==================================
// ======= 5/ Same-finger travel ====
// ==================================

check('sfb_distance counts a skipgram at half, per its finger factor', () => {
	// « ab » is an SFB of the left pinky: KeyA to KeyQ, 1.0308 key.
	const travel = Math.hypot(0.25, 1) * model.key_unit_mm * model.same_finger_factor.lp;
	const sfb = measure('aq').metrics.sfb_distance;
	assert.ok(Math.abs(sfb - 100 * travel) < 1e-9, `bigram ${sfb}`);
	// « adq »: no same-finger bigram, one skipgram in one trigram.
	const skip = measure('adq').metrics.sfb_distance;
	assert.ok(Math.abs(skip - 0.5 * 100 * travel) < 1e-9, `skipgram ${skip}`);
});

// =====================================
// ======= 6/ The pair matrix ==========
// =====================================

check("a bigram's classes hold no run counter", () => {
	const [pair] = E.bigramMatrix(LAYOUT, E.ngramsFromText('fr')).pairs;
	assert.deepStrictEqual(pair.events, ['sfb']);
});

// ======================================
// ======= 7/ Parts and long runs =======
// ======================================

check('the parts list each documented cell and no other', () => {
	const { parts } = measure('fr');
	assert.deepStrictEqual(Object.keys(parts.sfb), ['same_row', 'one_row', 'two_rows']);
	assert.deepStrictEqual(Object.keys(parts.row_jump), [
		'adjacent_one_row',
		'adjacent_two_rows',
		'one_apart_one_row',
		'one_apart_two_rows',
		'index_pinky_one_row',
		'index_pinky_two_rows'
	]);
});

check('a run of seven keys of one hand weighs the sixth multiplier plus one growth', () => {
	// Default run scale: length_6 is 5, growth 1, so 6 and hand_run 500 %.
	assert.equal(measure('fdsaerw').metrics.hand_run, 500);
});
