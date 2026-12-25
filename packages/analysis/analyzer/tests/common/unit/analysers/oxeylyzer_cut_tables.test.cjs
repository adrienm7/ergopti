// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_cut_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer On Cut Tables
 * DESCRIPTION:
 * A table cut to its most frequent n-grams, or the counts of one's own typing,
 * may hold more of a triple than of its pair. Oxeylyzer's estimate of the Shift
 * held along a run of spaces still ends.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: oxeylyzer_cut_tables');
const { engine, scores, data } = loadAnalysis();
const QWERTY = data.layouts.find((layout) => layout.id === 'qwerty');
const TIMES = 9;

const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9, `${actual}, expected ${expected}`);

/** A text's score, once some of its pair counts are changed. */
function scoreWith(text, pairs) {
	const table = engine.ngramsFromText(text);
	const bigrams = { ...table.bigrams, ...pairs };
	return scores.score('oxeylyzer', QWERTY, { ...table, bigrams });
}

check('a run of spaces with more triples than pairs still ends', () => {
	// « A », four spaces, « B »: Shift is held along the run, so the second capital
	// writes no Shift token, whatever the table kept of the pairs of spaces.
	const text = Array(TIMES).fill('A    B dog').join('\n');
	const whole = scoreWith(text, {});
	const cut = scoreWith(text, { '  ': 1 });
	assert.ok(whole.value !== 0, 'the text scores');
	near(cut.value, whole.value);
	for (const part of Object.keys(whole.parts)) near(cut.parts[part], whole.parts[part]);
});
