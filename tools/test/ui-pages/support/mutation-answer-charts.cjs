// tools/test/ui-pages/support/mutation-answer-charts.cjs

/**
 * ==============================================================================
 * MODULE: Answer Charts Test Loader
 * DESCRIPTION:
 * Loads the chart scripts of the answer window in one context and builds the
 * charts its mutation tests draw.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SCRIPTS = ['dom_utils.js', 'answer_drawing.js', 'answer_charts.js'];

/** @returns {object} window.AnswerCharts of a fresh context. */
function loadAnswerCharts() {
	const context = vm.createContext(withMutant({}));
	SCRIPTS.forEach((file) => {
		const filename = path.join(shared('ui'), file);
		vm.runInContext(fs.readFileSync(filename, 'utf8'), context, { filename });
	});
	return context.AnswerCharts;
}

/**
 * @param {Function} share Writes a share of a ring.
 * @returns {Function} chart(values, more, names): points named d1, d2… unless named.
 */
function chartMaker(share) {
	const words = {
		label: 'L',
		head: ['N', 'V'],
		valuesLabel: 'T',
		format: (value) => `${value}u`,
		share
	};
	return (values, more, names) => ({
		...words,
		points: values.map((value, i) => ({ name: names ? names[i] : `d${i + 1}`, value })),
		...more
	});
}

const one = () => 'a';

/** The drawing without its table, one tag per line. */
const drawn = (markup) =>
	markup.replace(/<details>[\s\S]*?<\/details>/, '[T]').replace(/></g, '>\n<');
/** Asserts a whole drawing, tag by tag. */
const same = (markup, expected, message) =>
	assert.equal(drawn(markup), expected.join('\n'), message);
const kind = (markup) => /class="is-([a-z]+)"/.exec(markup)[1];

module.exports = { chartMaker, drawn, kind, loadAnswerCharts, one, same };
