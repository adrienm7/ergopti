// packages/analysis/analyzer/tests/common/unit/measure/boards.test.cjs

/**
 * ==============================================================================
 * MODULE: The Board Each Layout Is Measured On
 * DESCRIPTION:
 * The documented « Thumb keys », « Optional keys » and « ErgoDox keys » rules of
 * the layout analysis, on layouts of a few keys:
 * which keys a layout keeps, which of its characters it loses, and which of
 * its pairs are counted.
 *
 * WHAT IS CHECKED:
 * 1. The left thumb types on one key: the one with the space, else the one it
 *    rests on, else the first used; its other keys are missing and spare.
 * 2. The ErgoDox's left thumb types on both 2-unit keys, whose letter then
 *    counts in the pairs.
 * 3. A space typed on a thumb key is in no pair but the thumb SFB, whatever
 *    was measured on the same keyboard before.
 * 4. The optional keys are on the board of the layouts that type on them
 *    only, and an angle-mod layout takes the angle fingering of an ISO board.
 * 5. keyNgrams is worked out once per table, layout and keyboard.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { assertNear, layoutOf } = require('../lib/analysis_measure_typist.cjs');

const check = createChecks('measure: boards');
const { engine: E } = loadAnalysis();

const measure = (layout, text, keyboard) => E.measure(layout, E.ngramsFromText(text), { keyboard });
const EMPTY = [null, null, null, null];

// ===================================
// ======= 1/ One left thumb key =====
// ===================================

check('the left thumb keeps the key it types its space on', () => {
	// On a Corne, the space on Space: the letter on NonConvert is lost, though
	// NonConvert is the key the thumb rests on.
	const layout = layoutOf({ KeyA: 'a', Space: ' ', NonConvert: 'e' });
	const { coverage } = measure(layout, 'a e', 'corne');
	assert.deepEqual(coverage.missingKeys, ['NonConvert']);
	assert.deepEqual(coverage.unsupportedChars, { e: 1 });
	assert.equal(coverage.typed, 2);
	assert.deepEqual(E.spareThumbKeys(layout, 'corne'), ['NonConvert']);
	// A key with a character on every level is lost like one with a single.
	const full = layoutOf({ KeyA: 'a', Space: ' ', NonConvert: ['e', 'E', 'é', 'É'] });
	assert.deepEqual(measure(full, 'a', 'corne').coverage.missingKeys, ['NonConvert']);
	// The space on any level counts, AltGr's too.
	const deep = layoutOf({ KeyA: 'a', Space: ['é', null, ' ', null], NonConvert: 'e' });
	assert.deepEqual(measure(deep, 'aé', 'corne').coverage.missingKeys, ['NonConvert']);
});

check('without a left space, the left thumb keeps the key it rests on', () => {
	// The space is the right thumb's (Convert), so NonConvert wins over Space.
	const layout = layoutOf({ KeyA: 'a', Convert: ' ', Space: 'i', NonConvert: 'e' });
	const { coverage } = measure(layout, 'aei', 'corne');
	assert.deepEqual(coverage.missingKeys, ['Space']);
	assert.deepEqual(coverage.unsupportedChars, { i: 1 });
	assert.deepEqual(E.spareThumbKeys(layout, 'corne'), ['Space']);
	// Used on another level than the base, it is used all the same.
	const shifted = layoutOf({ Convert: ' ', Space: 'i', NonConvert: [null, 'E', null, null] });
	assert.deepEqual(measure(shifted, 'E', 'corne').coverage.missingKeys, ['Space']);
});

check('else it keeps the only one it types on', () => {
	// A letter on Space, nothing on the rest key: Space is the thumb's key.
	const layout = layoutOf({ KeyA: 'a', Convert: ' ', Space: 'i', NonConvert: EMPTY });
	const { coverage, metrics } = measure(layout, 'ai', 'corne');
	assert.deepEqual(coverage.missingKeys, []);
	assert.equal(metrics.unsupported, 0);
	assert.deepEqual(E.spareThumbKeys(layout, 'corne'), ['NonConvert']);
	// The rest key may be absent from the layout as well as empty.
	const absent = layoutOf({ KeyA: 'a', Convert: ' ', Space: 'i' });
	assert.deepEqual(measure(absent, 'ai', 'corne').coverage.missingKeys, []);
	assert.deepEqual(E.spareThumbKeys(absent, 'corne'), ['NonConvert']);
	// Nothing on either: the rest key stays free for a character, Space is spare.
	assert.deepEqual(E.spareThumbKeys(layoutOf({ KeyA: 'a' }), 'corne'), ['Space']);
	// One left thumb key on the board: none is spare.
	assert.deepEqual(E.spareThumbKeys(layoutOf({ KeyA: 'a' }), 'iso'), []);
});

check('the spare keys follow the fingering profile', () => {
	// NonConvert given to the right thumb: the left one has Space alone.
	const profile = { id: 'right', fingers: { NonConvert: 'rt' } };
	const layout = layoutOf({ KeyA: 'a', Space: ' ' });
	assert.deepEqual(E.spareThumbKeys(layout, 'corne'), ['NonConvert']);
	assert.deepEqual(E.spareThumbKeys(layout, 'corne', profile), []);
});

check('the right thumb keeps all its keys', () => {
	const layout = layoutOf({ KeyA: 'a', Convert: 'u', KanaMode: 'i', Space: ' ' });
	assert.deepEqual(measure(layout, 'aui', 'corne').coverage.missingKeys, []);
});

// =====================================
// ======= 2/ Two left thumb keys ======
// =====================================

check('the ErgoDox left thumb types on both 2-unit keys', () => {
	const layout = layoutOf({ KeyF: 'f', NonConvert: ' ', Space: 'u' });
	assert.deepEqual(E.spareThumbKeys(layout, 'ergodox'), []);
	const { coverage, metrics } = measure(layout, 'fu', 'ergodox');
	assert.deepEqual(coverage.missingKeys, []);
	// Left index then left thumb, the order after the index: an inward roll.
	assert.equal(coverage.bigrams, 1);
	assert.equal(metrics.roll_in, 100);
	// The space beside it is a thumb SFB, and no pair with the finger.
	const spaced = measure(layout, 'u f', 'ergodox');
	assert.equal(spaced.coverage.bigrams, 1);
	assert.equal(spaced.metrics.sfb, 100);
});

check('the outer 2-unit key is spare while the layout types nothing there', () => {
	const alone = layoutOf({ KeyF: 'f', NonConvert: 'e', Convert: ' ' });
	assert.deepEqual(E.spareThumbKeys(alone, 'ergodox'), ['Space']);
	const empty = layoutOf({ KeyF: 'f', NonConvert: 'e', Convert: ' ', Space: EMPTY });
	assert.deepEqual(E.spareThumbKeys(empty, 'ergodox'), ['Space']);
	// Both typed, the space elsewhere: both letters are in the pairs.
	const both = layoutOf({ KeyF: 'f', NonConvert: 'e', Convert: ' ', Space: 'u' });
	assert.deepEqual(E.spareThumbKeys(both, 'ergodox'), []);
	assert.equal(measure(both, 'fuf', 'ergodox').coverage.bigrams, 2);
	assert.equal(measure(both, 'fef', 'ergodox').coverage.bigrams, 2);
	// No space anywhere changes nothing to that.
	const spaceless = layoutOf({ KeyF: 'f', NonConvert: 'e', Space: 'u' });
	assert.equal(measure(spaceless, 'fuf', 'ergodox').coverage.bigrams, 2);
	// A space on both: neither is in a pair.
	const spaces = layoutOf({ KeyF: 'f', NonConvert: ' ', Space: [' ', 'U', null, null] });
	assert.equal(measure(spaces, 'fUf', 'ergodox').coverage.bigrams, 0);
});

check('a left thumb key no board types on together is lost there too', () => {
	// A profile gives the ErgoDox's Convert to the left thumb: with the space on
	// a 2-unit key, the two of them are typed together and Convert is not.
	const profile = { id: 'left', fingers: { Convert: 'lt' } };
	const typed = layoutOf({ KeyF: 'f', NonConvert: ' ', Space: 'u', Convert: 'e' });
	assert.deepEqual(E.spareThumbKeys(typed, 'ergodox', profile), ['Convert']);
	// With the space on Convert, that key is the thumb's one.
	const other = layoutOf({ KeyF: 'f', NonConvert: 'e', Space: 'u', Convert: ' ' });
	assert.deepEqual(
		E.spareThumbKeys(other, 'ergodox', profile).sort(),
		['NonConvert', 'Space'].sort()
	);
	// And a 2-unit key given to the right thumb is not the left one's.
	const right = { id: 'right', fingers: { Space: 'rt' }, home: { rt: 'AltRight' } };
	const split = layoutOf({ KeyF: 'f', NonConvert: ' ', Space: 'u' });
	assert.deepEqual(E.spareThumbKeys(split, 'ergodox', right), []);
	const result = E.measure(split, E.ngramsFromText('u u'), { keyboard: 'ergodox', profile: right });
	assert.equal(result.metrics.sfb, 0);
});

// ============================
// ======= 3/ The space =======
// ============================

check('a space on a thumb key is in no pair but the thumb SFB', () => {
	// Right thumb: the space on Convert, « e » on KanaMode (a key apart).
	const layout = layoutOf({ KeyJ: 'j', Convert: ' ', KanaMode: 'e' });
	const { coverage, metrics } = measure(layout, 'j e j', 'corne');
	// j space, space e, e space, space j: the two with e are SFBs.
	assert.equal(coverage.bigrams, 2);
	assert.equal(metrics.sfb, 100);
	assert.equal(coverage.trigrams, 0);
	// Without its thumb letter, the space makes no pair at all.
	assert.equal(measure(layout, 'j j', 'corne').coverage.bigrams, 0);
});

check('each layout has its own thumb keys, in any order of measure', () => {
	const spaceRight = layoutOf({ KeyJ: 'j', Convert: ' ' });
	const letterRight = layoutOf({ KeyJ: 'j', Convert: 'e', KanaMode: ' ' });
	const letters = layoutOf({ KeyJ: 'j', Convert: 'e', KanaMode: 'i' });
	const loses = layoutOf({ KeyJ: 'j', Space: ' ', NonConvert: 'e' });
	const pairs = (layout, text) => measure(layout, text, 'corne').coverage.bigrams;
	for (let round = 0; round < 2; round++) {
		assert.equal(pairs(spaceRight, 'j j'), 0);
		assert.equal(pairs(letterRight, 'jej'), 2);
		assert.equal(pairs(letterRight, 'j j'), 0);
		assert.equal(pairs(letters, 'jij'), 2);
		assert.equal(pairs(loses, 'jej'), 0);
	}
	// A key named by several layouts of the same sort shares one board.
	const board = (layout) => E.keyNgrams(layout, E.ngramsFromText('j'), { keyboard: 'corne' }).board;
	assert.equal(board(spaceRight), board(layoutOf({ KeyA: 'a', Convert: ' ' })));
	assert.notEqual(board(spaceRight), board(letterRight));
	assert.equal(board(letters), E.keyboard('corne'));
	assert.equal(E.keyboard('corne').index.has('NonConvert'), true);
});

check("a layout no thumb rule touches is measured on the keyboard's own board", () => {
	const boardOf = (layout, keyboard) =>
		E.keyNgrams(layout, E.ngramsFromText('j'), { keyboard }).board;
	// A thumb key left empty is not one the layout loses.
	const empty = layoutOf({ KeyJ: 'j', Space: EMPTY, NonConvert: 'e' });
	assert.equal(boardOf(empty, 'corne'), E.keyboard('corne'));
	// The space on a thumb key an ISO board does not have.
	assert.equal(boardOf(layoutOf({ KeyJ: 'j', Convert: ' ' }), 'iso'), E.keyboard('iso'));
	// The ErgoDox's inner 2-unit key is in the pairs already.
	const inner = layoutOf({ KeyJ: 'j', Space: ' ', NonConvert: 'e' });
	assert.equal(boardOf(inner, 'ergodox'), E.keyboard('ergodox'));
});

check('a thumb pair is no scissor, stretch or row jump', () => {
	// G (lateral, the left index) then the left thumb's rest key: a roll, and
	// nothing the rows or the columns would add to two fingers.
	const layout = layoutOf({ KeyG: 'g', KeyV: 'v', NonConvert: 'e', Convert: ' ' });
	const { metrics } = measure(layout, 'ge\neg\nve', 'corne');
	assertNear(metrics.roll_in, (100 * 2) / 3, 'roll_in');
	assertNear(metrics.roll_out, 100 / 3, 'roll_out');
	for (const id of ['lsb', 'scissors', 'half_scissors', 'row_jump', 'pinky_ring'])
		assert.equal(metrics[id], 0, id);
});

// ======================================
// ======= 4/ Optional and angle ========
// ======================================

check('Tab, Enter and the right Control are keys of the layouts that type there', () => {
	for (const code of ['Tab', 'Enter', 'ControlRight']) {
		const typing = layoutOf({ KeyA: 'a', [code]: 'q' });
		assert.equal(E.layoutKeyboard(typing, 'iso').index.has(code), true, code);
		assert.deepEqual(measure(typing, 'q', 'iso').coverage.missingKeys, [], code);
		const deep = layoutOf({ KeyA: 'a', [code]: [null, null, null, 'q'] });
		assert.equal(E.layoutKeyboard(deep, 'iso').index.has(code), true, code);
	}
	for (const empty of [layoutOf({ KeyA: 'a' }), layoutOf({ KeyA: 'a', Tab: EMPTY })])
		assert.equal(E.layoutKeyboard(empty, 'iso'), E.keyboard('iso'));
});

check('an angle-mod layout takes the angle fingering of an ISO board', () => {
	// « z » then « a »: one finger by the standard fingering, the ring finger
	// then the pinky by the angle one.
	const keys = { KeyZ: 'z', KeyA: 'a' };
	const angle = layoutOf(keys, { fingering: 'angle' });
	const standard = layoutOf(keys);
	assert.equal(measure(standard, 'za', 'iso').metrics.sfb, 100);
	assert.equal(measure(angle, 'za', 'iso').metrics.sfb, 0);
	assert.equal(measure(angle, 'za', 'iso').metrics.roll_out, 100);
	assert.equal(E.layoutKeyboard(angle, 'iso').id, 'iso_angle');
	// Another board keeps its own fingering.
	assert.equal(E.layoutKeyboard(angle, 'ansi').id, 'ansi');
	assert.equal(measure(angle, 'za', 'ansi').metrics.sfb, 100);
	// A profile with a base fingering decides; one without leaves the angle.
	const based = { id: 'p', base: 'standard' };
	assert.equal(E.layoutKeyboard(angle, 'iso', based).id, 'iso');
	assert.equal(E.layoutKeyboard(angle, 'iso', { id: 'p' }).id, 'iso_angle');
	assert.equal(E.layoutKeyboard(angle, 'iso', { id: 'p' }).profile.id, 'p');
	assert.equal(E.layoutKeyboard(standard, 'iso', { id: 'p' }).profile.id, 'p');
});

// ============================
// ======= 5/ keyNgrams =======
// ============================

check('keyNgrams is worked out once per table, layout and keyboard', () => {
	const layout = layoutOf({ KeyA: 'a', KeyS: 's' });
	const other = layoutOf({ KeyA: 's', KeyS: 'a' });
	const text = E.ngramsFromText('as');
	const once = E.keyNgrams(layout, text);
	assert.equal(once.board.id, 'iso');
	assert.equal(E.keyNgrams(layout, text, { keyboard: 'iso' }), once);
	assert.equal(E.keyNgrams(layout, E.prepareNgrams(text)), once);
	assert.equal(E.keyNgrams(layout, text, { keyboard: 'ansi' }).board.id, 'ansi');
	assert.equal(E.keyNgrams(layout, text), once);
	const code = (n, a, b) => n.board.index.get(a) * n.KEY_BASE + n.board.index.get(b);
	assert.deepEqual([...once.bigrams], [[code(once, 'KeyA', 'KeyS'), 1]]);
	const swapped = E.keyNgrams(other, text);
	assert.deepEqual([...swapped.bigrams], [[code(swapped, 'KeyS', 'KeyA'), 1]]);
	assert.equal(E.keyNgrams(layout, E.ngramsFromText('ssa')).chars, 3);
});
