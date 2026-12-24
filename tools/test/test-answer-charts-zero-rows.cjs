// tools/test/test-answer-charts-zero-rows.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Rows Of Zeros
 * DESCRIPTION:
 * Rows whose values are all zero draw empty bars, not a width of NaN, which the
 * browser refuses (rows-all-zero).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const { withMutant } = require('./support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'])
	vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);

/** The rows of these values, with the marks of a target when one is given. */
function rows(values, target) {
	return context.AnswerCharts.columns(
		{
			label: 'L',
			head: ['N', 'V'],
			valuesLabel: 'T',
			format: String,
			rows: true,
			target,
			points: values.map((value, i) => ({ name: `d${i}`, value }))
		},
		{ width: 300, height: 200 }
	);
}
const widths = (markup) =>
	[...markup.matchAll(/<rect class="mark"[^>]* width="([^"]*)"/g)].map((match) => match[1]);

const empty = rows([0, 0], { name: 'A', values: [0, 0] });
assert.deepEqual(widths(empty), ['0', '0']);
assert.doesNotMatch(empty, /NaN|Infinity/);
const left = /<rect class="mark" x="([^"]*)"/.exec(empty)[1];
const aims = [...empty.matchAll(/class="target" x1="([^"]*)"/g)].map((match) => match[1]);
assert.deepEqual(aims, [left, left], 'a target of zero is at the start of the row');

// A zero beside other values, and a target above zeros, keep their proportions.
const [half, none, full] = widths(rows([1, 0, 2])).map(Number);
assert.ok(full > 0 && none === 0);
assert.ok(Math.abs(half - full / 2) <= 0.1);
assert.deepEqual(widths(rows([0], { name: 'A', values: [3] })), ['0']);

console.log('[OK] rows of zeros have empty bars');
