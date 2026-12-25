// packages/analysis/analyzer/tests/common/unit/measure/context_after_text.test.cjs

/**
 * ==============================================================================
 * MODULE: Context Keys After A Text Typed At Once
 * DESCRIPTION:
 * A magic key may type a text of several characters in one press. The repeat or
 * magic key pressed next reads the end of that text, as it would had it been
 * typed key by key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: context_after_text');
const { engine } = loadAnalysis();

const EMPTY = [null, null, null, null];
const key = (char) => [char, null, null, null];
const on = (action) => [action, null, null, null];
// After « a », F types « tn » in one press.
const TEXT_KEY = { magic: 'text' };
const MAGIC = {
	text: { rules: [{ after: 'a', types: 'tn' }] },
	letter: { rules: [{ after: 'n', types: 'x' }] }
};

/** Key → presses for one text, J holding the given action. */
function pressesOf(text, action, more = {}) {
	const rows = {
		KeyQ: key('a'),
		KeyW: key('t'),
		KeyO: key('n'),
		KeyF: EMPTY,
		KeyJ: EMPTY,
		...more
	};
	const { keys, coverage } = engine.measure(
		{ id: 't', rows, context: { KeyF: on(TEXT_KEY), KeyJ: on(action) }, magic: MAGIC },
		engine.ngramsFromText(text)
	);
	assert.equal(coverage.unsupported, 0);
	return Object.fromEntries(
		Object.entries(keys)
			.filter(([, { presses }]) => presses > 0)
			.map(([code, { presses }]) => [code, Math.round((presses * coverage.presses) / 100)])
	);
}

check('a magic key reads the last character of the text', () => {
	assert.deepEqual(pressesOf('atnx', { magic: 'letter' }), { KeyQ: 1, KeyF: 1, KeyJ: 1 });
});

check('a repeat key repeats the last character of the text', () => {
	assert.deepEqual(pressesOf('atnn', { repeat: 1 }), { KeyQ: 1, KeyF: 1, KeyJ: 1 });
});

check('a repeat key types nothing the text does not end with', () => {
	// The digits name no part of the text: 0 has its own key.
	const digits = { Digit0: key('0') };
	assert.deepEqual(pressesOf('atn0', { repeat: 1 }, digits), { KeyQ: 1, KeyF: 1, Digit0: 1 });
});
