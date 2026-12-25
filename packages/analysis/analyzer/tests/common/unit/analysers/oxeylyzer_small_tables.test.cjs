// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_small_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer On Small Tables
 * DESCRIPTION:
 * A count table without its text's own counts estimates Oxeylyzer's totals; on
 * a table of a few dozen n-grams the totals averaged over must stay above 0.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: oxeylyzer_small_tables');
const { engine, scores, data } = loadAnalysis();
const QWERTY = data.layouts.find((layout) => layout.id === 'qwerty');
// An indented list: its runs of spaces make the total an estimate.
const TEXT = 'to do:\n    Buy milk\n    call Tom';
const ROLLS = ['inrolls', 'outrolls'];

for (const times of [1, 2, 3, 5])
	check(`a list written ${times} times scores near its text`, () => {
		const text = Array(times).fill(TEXT).join('\n');
		const table = engine.ngramsFromText(text);
		const estimated = scores.score('oxeylyzer', QWERTY, table);
		const exact = scores.score('oxeylyzer', QWERTY, {
			...table,
			analysers: scores.textTables(text)
		});
		assert.ok(Number.isFinite(exact.value) && exact.value !== 0, 'the text scores');
		// Most counts of so short a text are 1, and the mean loss takes a good
		// part of each: the estimate keeps the sign and the order of size.
		assert.ok(
			Math.abs(estimated.value - exact.value) < Math.abs(exact.value) / 2,
			`${estimated.value} against ${exact.value}`
		);
		// Saving a count as a percentage loses one at most, and gains none: a
		// roll the text holds is still one, and never a larger share.
		const present = ROLLS.filter((part) => exact.parts[part] > 0);
		assert.ok(present.length > 0, 'the text rolls');
		for (const part of present) {
			assert.ok(estimated.parts[part] > 0, `${part}: ${estimated.parts[part]}`);
			assert.ok(
				estimated.parts[part] <= exact.parts[part] + 1e-9,
				`${part}: ${estimated.parts[part]} above ${exact.parts[part]}`
			);
		}
	});
