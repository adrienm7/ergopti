// tools/test/ui-pages/support/answer-charts.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Loader
 * DESCRIPTION:
 * Runs the shared answer charts in a vm context and gives them plain values.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const context = vm.createContext(withMutant({}));
for (const file of ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'])
	vm.runInContext(fs.readFileSync(repoPaths.abs('lab.ui', file), 'utf8'), context);

/** A chart of the given values, named d0, d1…, with more fields when given. */
const chartOf = (values, more) => ({
	label: 'L',
	head: ['N', 'V'],
	valuesLabel: 'T',
	format: String,
	share: String,
	points: values.map((value, i) => ({ name: `d${i}`, value })),
	...more
});

module.exports = { AnswerCharts: context.AnswerCharts, chartOf };
