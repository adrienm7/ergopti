// packages/analysis/analyzer/tests/common/unit/measure/thumb_letter_pairs.test.cjs

/**
 * ==============================================================================
 * MODULE: Pairs Of A Letter On The ErgoDox's Space
 * DESCRIPTION:
 * A character on a thumb key takes part in the pairs like a finger's key; only
 * the space stays out of them. The ErgoDox's left thumb types on two keys: a
 * letter on the first of them counts whether or not the second is used.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('measure: thumb_letter_pairs');
const { engine } = loadAnalysis();
const key = (char) => [char, null, null, null];

/** The metrics of « fuf », u on the left thumb's Space and the space on the right thumb. */
const measured = (more = {}, text = 'fuf') =>
	engine.measure(
		{ id: 't', rows: { KeyF: key('f'), Space: key('u'), Convert: key(' '), ...more } },
		engine.ngramsFromText(text),
		{ keyboard: 'ergodox' }
	);

check('a letter on Space rolls with the fingers, alone on its thumb or not', () => {
	for (const more of [{}, { NonConvert: key('e') }]) {
		const { metrics, coverage } = measured(more);
		// f then u goes in toward the thumb, u then f comes out.
		assert.equal(coverage.bigrams, 2);
		assert.equal(metrics.roll_in, 50);
		assert.equal(metrics.roll_out, 50);
	}
});

check('the space stays out of the pairs', () => {
	assert.equal(measured({}, 'f f').coverage.bigrams, 0);
	const typed = { rows: { KeyF: key('f'), Space: key(' ') }, id: 't' };
	const { coverage } = engine.measure(typed, engine.ngramsFromText('f f'), { keyboard: 'ergodox' });
	assert.equal(coverage.bigrams, 0);
});
