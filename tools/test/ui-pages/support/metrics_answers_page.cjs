// tools/test/ui-pages/support/metrics_answers_page.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Answers Page Harness
 * DESCRIPTION:
 * Reads a whole answer of the metrics windows: its sentences as their key and
 * values, its figure, and everything its drawing is given.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');

const plain = (value) => JSON.parse(JSON.stringify(value));
const spaced = (value) =>
	typeof value === 'string' ? value.replace(/[\u00a0\u202f]/g, ' ') : value;

/**
 * Makes the answers of a loaded page readable.
 * @param {{context: object}} page A page of metrics-apps-page.cjs.
 * @returns {{evaluate: Function, whole: function(object): object}}
 */
function readAnswers({ context }) {
	context._t = (key) => key;
	context.answer_fill = (key, values) => [key, ...Object.values(values)].join('|');
	const asIs = (chart) => chart;
	Object.assign(context.AnswerCharts, { columns: asIs, donut: asIs, line: asIs });
	/** An answer and its chart: the names and values of its points, and its other settings. */
	const whole = ({ draw, ...words }) => {
		const texts = Object.fromEntries(
			Object.entries(words).map(([part, value]) => [part, spaced(value)])
		);
		if (!draw) return texts;
		const { points, format, axis, valuesLabel, share, ...settings } = draw({});
		const chart = plain(settings);
		return {
			...texts,
			points: plain(points).map(({ name, value }) => [spaced(name), value]),
			chart,
			writes: { format, axis, share }
		};
	};
	return { evaluate: (code) => vm.runInContext(code, context), whole, plain, spaced };
}

module.exports = { readAnswers };
