// packages/analysis/analyzer/tests/common/unit/planner/two_plans.test.cjs

/**
 * ==============================================================================
 * MODULE: Typing Plan, Two Plans On One Corpus
 * DESCRIPTION:
 * Plans made on one corpus table share their work on its n-grams. Each still
 * chooses its ways for its own layout, whichever plan was made after it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('planner: two_plans');
const { engine } = loadAnalysis();

/** « x » on both index fingers, « r » and « u » on the keys above them. */
const at = (r, u) => ({
	id: 'twice',
	rows: Object.fromEntries(
		Object.entries({ KeyF: 'x', KeyJ: 'x', [r]: 'r', [u]: 'u' }).map(([code, char]) => [
			code,
			[char, null, null, null]
		])
	)
});
/** The way « x » is typed after « r », then after « u ». */
const afterEach = (plan) => ['r', 'u'].map((before) => plan.choose(before, 'x', null));

check('a plan keeps its choices once another layout is planned', () => {
	const table = engine.prepareNgrams(engine.ngramsFromText('rx ux rxu'));
	const first = engine.typingPlan(at('KeyR', 'KeyU'), table);
	// The hand that did not type the letter before types « x ».
	assert.deepEqual(afterEach(first), [1, 0]);
	const mirrored = engine.typingPlan(at('KeyU', 'KeyR'), table);
	assert.deepEqual(afterEach(first), [1, 0]);
	assert.deepEqual(afterEach(mirrored), [0, 1]);
});
