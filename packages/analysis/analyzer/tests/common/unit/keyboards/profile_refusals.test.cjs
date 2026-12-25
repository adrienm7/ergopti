// packages/analysis/analyzer/tests/common/unit/keyboards/profile_refusals.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Profile And Board Refusals Test
 * DESCRIPTION:
 * What fingeringProfile and keyboard refuse, with the codes and values a page
 * translates, and what they accept.
 *
 * WHAT IS CHECKED:
 * 1. A checked profile: defaults and kept fields.
 * 2. Unknown base, finger and key, on the fingers and home maps.
 * 3. An unknown keyboard, a home key off the board or of another finger.
 * 4. The engine without its generated data.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('keyboards: profile_refusals');
const { engine: E } = loadAnalysis();

// ===========================
// ======= 1/ Helpers ========
// ===========================

/** Asserts a body throws the AnalysisError of this code, values and message. */
const refuses = (body, code, values, message) =>
	assert.throws(body, (error) => {
		assert.ok(error instanceof E.AnalysisError);
		assert.equal(error.code, code);
		assert.deepStrictEqual(error.values, values);
		assert.equal(error.message, `layout_analysis: ${message}`);
		return true;
	});

// ====================================
// ======= 2/ Profile content =========
// ====================================

check('an empty profile is a custom one that changes nothing', () => {
	assert.deepStrictEqual(E.fingeringProfile({}), {
		id: 'custom',
		name: '',
		base: undefined,
		fingers: {},
		home: {}
	});
});

check('a profile keeps its identity, base and maps', () => {
	const profile = {
		id: 'mine',
		name: 'My hand',
		base: 'angle',
		fingers: { KeyT: 'lm' },
		home: { lp: 'KeyQ' }
	};
	assert.deepStrictEqual(E.fingeringProfile(profile), profile);
});

check('a key of a split board only may be fingered', () => {
	const fingers = { LeftOuterTop: 'lp' };
	assert.deepStrictEqual(E.fingeringProfile({ fingers }).fingers, fingers);
	// It has no row-staggered geometry: the ISO board does without it.
	assert.equal(E.keyboard('iso', { fingers }).index.has('LeftOuterTop'), false);
});

check('a key the split board lacks is left off it', () => {
	assert.equal(E.keyboard('corne', { fingers: { Digit1: 'lp' } }).index.has('Digit1'), false);
});

// ===============================
// ======= 3/ Refusals ===========
// ===============================

check('a profile must be an object', () => {
	for (const profile of [null, 'angle', 5, false])
		refuses(
			() => E.fingeringProfile(profile),
			'fingering_not_object',
			{},
			'a fingering profile is an object'
		);
});

check('an unknown base fingering is named', () => {
	refuses(
		() => E.fingeringProfile({ base: 'dvorak' }),
		'fingering_unknown_base',
		{ base: 'dvorak' },
		'unknown fingering dvorak'
	);
});

check('an unknown key is named, on either map', () => {
	for (const profile of [{ fingers: { Nope: 'lp' } }, { home: { lp: 'Nope' } }])
		refuses(
			() => E.fingeringProfile(profile),
			'fingering_unknown_key',
			{ key: 'Nope' },
			'unknown key Nope'
		);
});

check('an unknown finger is named, on either map', () => {
	for (const profile of [{ fingers: { KeyA: 'zz' } }, { home: { zz: 'KeyA' } }])
		refuses(
			() => E.fingeringProfile(profile),
			'fingering_unknown_finger',
			{ finger: 'zz' },
			'unknown finger zz'
		);
});

check('a fingering of the data naming an unknown finger is refused', () => {
	const { engine } = loadAnalysis({
		change(changed) {
			changed.model.fingerings.standard.KeyA = 'zz';
		}
	});
	assert.throws(() => engine.keyboard('iso'), {
		code: 'fingering_unknown_finger',
		message: 'layout_analysis: unknown finger zz'
	});
});

check('an unknown keyboard is named', () => {
	assert.throws(() => E.keyboard('nope'), {
		message: 'layout_analysis: unknown keyboard nope'
	});
});

check('a home key must be on the keyboard', () => {
	refuses(
		() => E.keyboard('ansi', { home: { lp: 'IntlBackslash' } }),
		'home_key_not_on_keyboard',
		{ key: 'IntlBackslash', finger: 'lp', keyboard: 'ansi' },
		'home key IntlBackslash of lp is not on ansi'
	);
});

check('a home key must be pressed by its own finger, the shared space bar aside', () => {
	refuses(
		() => E.keyboard('iso', { home: { lp: 'KeyS' } }),
		'home_key_other_finger',
		{ key: 'KeyS', finger: 'lp' },
		'home key KeyS is not pressed by lp'
	);
	// The default profile rests both thumbs on the space bar.
	const board = E.keyboard('iso', { home: { rt: 'Space' } });
	assert.equal(board.homeOf[5], board.index.get('Space'));
});

check('the engine needs its generated data first', () => {
	for (const LAYOUT_ANALYSIS_DATA of [undefined, null]) {
		const { engine } = loadAnalysis({ globals: { LAYOUT_ANALYSIS_DATA } });
		assert.throws(() => engine.keyboard('iso'), {
			message: 'layout_analysis: load _generated/analysis_data.js before the engine'
		});
	}
});
