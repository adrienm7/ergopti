// packages/analysis/analyzer/tests/common/unit/keyboards/codes.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Key Code Lists Test
 * DESCRIPTION:
 * The lists of keys the engine gives the codegen and the pages: held keys,
 * typing keys, the boards' extra keys and the thumb keys, and the library.
 *
 * WHAT IS CHECKED:
 * 1. heldCodes and heldCodesOf.
 * 2. typingCodes: standard keys but the modifiers, the thumb keys, then the
 *    board-only keys, each once.
 * 3. boardExtraCodes: the extra keys of the row-staggered boards, thumbs aside.
 * 4. thumbKeys, modTapThumbKeys and libraryLayouts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: codes');
const { engine: E } = loadAnalysis();

/** A model small enough to list by hand. */
const MODEL = {
	modifier_keys: { shift: 'ShiftX', altgr: 'AltX' },
	held_keys: ['CapsX'],
	fingerings: { standard: { KeyA: 'lp', ShiftX: 'lp', CapsX: 'lp', AltX: 'rt', Space: 'lt' } },
	thumb_keys: ['ThumbA', 'ThumbB'],
	board_only_keys: ['OuterA', 'ThumbB', 'OuterB'],
	keyboards: {
		plain: {},
		one: { extra_fingers: { Extra: 'rp', ThumbA: 'lt' } },
		two: { extra_fingers: { Extra: 'rp', Other: 'rp' } }
	}
};

// ===========================
// ======= 1/ Held keys ======
// ===========================

check('the held keys are the modifiers then the level keys', () => {
	assert.deepStrictEqual(E.heldCodes(MODEL), ['ShiftX', 'AltX', 'CapsX']);
	assert.deepStrictEqual(E.heldCodes(), ['ShiftRight', 'ShiftLeft', 'AltRight', 'CapsLock']);
});

check('a held key a layout types on is a character key of that layout', () => {
	const layout = (rows) => ({ rows });
	assert.deepStrictEqual(E.heldCodesOf(layout({})), E.heldCodes());
	assert.deepStrictEqual(
		E.heldCodesOf(layout({ CapsLock: [null, null, null, null] })),
		E.heldCodes()
	);
	assert.deepStrictEqual(E.heldCodesOf(layout({ CapsLock: ['a', null, null, null] })), [
		'ShiftRight',
		'ShiftLeft',
		'AltRight'
	]);
});

// ==============================
// ======= 2/ Typing keys =======
// ==============================

check('the typing keys: standard but the modifiers, thumbs, then board-only', () => {
	// A held key stays (Caps Lock), a modifier goes, ThumbB is listed once.
	assert.deepStrictEqual(E.typingCodes(MODEL), [
		'KeyA',
		'CapsX',
		'Space',
		'ThumbA',
		'ThumbB',
		'OuterA',
		'OuterB'
	]);
	const real = E.typingCodes();
	for (const code of ['KeyA', 'CapsLock', 'Tab', 'NonConvert', 'LeftOuterTop'])
		assert.ok(real.includes(code), code);
	for (const code of ['ShiftLeft', 'ShiftRight', 'AltRight', 'IntlYen'])
		assert.equal(real.includes(code), false, code);
	assert.equal(new Set(real).size, real.length);
});

// =====================================
// ======= 3/ Extra board keys =========
// =====================================

check("the boards' extra keys, each once, without the thumbs'", () => {
	assert.deepStrictEqual(E.boardExtraCodes(MODEL), ['Extra', 'Other']);
	assert.deepStrictEqual(E.boardExtraCodes(), ['IntlYen', 'IntlRo']);
});

// ==========================================
// ======= 4/ Thumb keys and library ========
// ==========================================

check('the thumb keys are copies of the model lists', () => {
	const first = E.thumbKeys();
	assert.ok(first.includes('NonConvert'));
	first.push('mine');
	assert.equal(E.thumbKeys().includes('mine'), false);
	assert.deepStrictEqual(E.modTapThumbKeys(), ['RightThumbOuter']);
	E.modTapThumbKeys().push('mine');
	assert.deepStrictEqual(E.modTapThumbKeys(), ['RightThumbOuter']);
});

check('the library comes checked, in the library shape', () => {
	const { engine, data } = loadAnalysis({
		change(changed) {
			changed.layouts = changed.layouts.slice(0, 2);
		}
	});
	const library = engine.libraryLayouts();
	assert.deepStrictEqual(
		library.map((layout) => layout.id),
		data.layouts.map((layout) => layout.id)
	);
	// Normalised: a layout with no dead key still has its empty map.
	for (const layout of library) assert.equal(typeof layout.dead, 'object');
	assert.notEqual(library[0], data.layouts[0]);
});
