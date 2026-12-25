// packages/analysis/analyzer/tests/common/unit/scoring/free_reference.test.cjs

/**
 * ==============================================================================
 * MODULE: Mark Against A Free Reference
 * DESCRIPTION:
 * The mark is an index on QWERTY's cost, so settings under which QWERTY costs
 * nothing are refused, and the refusal quotes that cost as a reader writes it:
 * a page formats a negative zero as « -0 ».
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: free_reference');
const { engine } = loadAnalysis();

/** The values of the refusal a call throws. */
function refusedValues(call) {
	let refusal;
	assert.throws(call, (error) => {
		refusal = error;
		return error.code === 'mark_reference_cost';
	});
	return refusal.values;
}

check('a total of 0 is quoted as a cost of 0, never -0', () => {
	// deepStrictEqual tells -0 from 0.
	assert.deepStrictEqual(
		refusedValues(() => engine.markIndex(0, 0)),
		{ cost: 0 }
	);
	assert.deepStrictEqual(
		refusedValues(() => engine.markIndex(0, -0)),
		{ cost: 0 }
	);
});

check('a rewarded reference is quoted as a negative cost', () => {
	assert.deepStrictEqual(
		refusedValues(() => engine.markIndex(5, 3)),
		{ cost: -3 }
	);
});

check('a score whose weights are all 0 quotes the same cost of 0', () => {
	const layout = { id: 't', rows: { KeyA: ['a', null, null, null] } };
	const result = engine.analyse(layout, engine.ngramsFromText('aa'), {});
	const none = Object.fromEntries(Object.keys(engine.defaultWeights()).map((id) => [id, 0]));
	assert.deepStrictEqual(
		refusedValues(() => engine.score(result, none)),
		{ cost: 0 }
	);
});
