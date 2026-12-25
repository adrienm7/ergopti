// tools/test/analyzer-comparer/answers-page.cjs

/**
 * ==============================================================================
 * MODULE: A Hand-Built Page for the Answer Blocks
 * DESCRIPTION:
 * What the answers-*.test.cjs gates call comparer/answers.js with: a page object
 * built by hand, so each sentence, figure and drawn value is stated for a known
 * set of layouts.
 *
 * FEATURES & RATIONALE:
 * 1. The words and formats of the page are stand-ins that keep their arguments,
 *    so an expected text names the locale key and every value put in it.
 * 2. The drawings are the real AnswerCharts: each call is noted, then drawn, so
 *    a chart the renderer refuses fails here too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

globalThis.window = globalThis;
for (const file of [
	'dom_utils.js',
	'answer_drawing.js',
	'answer_charts.js',
	'layout_analysis/comparer/answers.js'
]) {
	const full = path.join(shared('ui'), file);
	vm.runInThisContext(fs.readFileSync(full, 'utf8'), { filename: full });
}

// The last chart asked of the renderer.
let asked = null;
for (const kind of ['columns', 'donut']) {
	const real = AnswerCharts[kind];
	AnswerCharts[kind] = (chart, size) => {
		const markup = real(chart, size);
		asked = { kind, chart, size, markup };
		return markup;
	};
}

// ================================
// ======= The page stand-in ======
// ================================

/** A translation that keeps its key and its values. */
const t = (key, values) => (values === undefined ? key : `${key}${JSON.stringify(values)}`);
const T = (key, values) => t(`layout_analysis.${key}`, values);
const say = (key, values) => T(`answer.${key}`, values);
const format = (value, digits) => `n${digits}:${value}`;
const percent = (value, digits) => `p${digits}:${value}`;
const metricName = (id) => `M(${id})`;

const SIZE = { width: 900, height: 300 };

/** One compared result. */
function result(name, mark, more = {}) {
	return { layout: { id: name.toLowerCase(), name }, score: { mark }, metrics: {}, ...more };
}

/** Results by mark, in the order given. */
const marked = (...marks) => marks.map((mark, i) => result(`L${i}`, mark));

/** A page over some results; `more` replaces any of its members. */
function pageOf(results, more = {}, state = {}) {
	return {
		state: { results, details: null, versus: null, ...state },
		t,
		format,
		percent,
		measured: (id, value) => `${id}=${value}`,
		metricName,
		shown: () => results,
		status: () => '',
		standing: () => ({}),
		better: () => 'lower',
		boards: () => results,
		...more
	};
}

const answerOf = (page, view) => window.LAYOUT_ANALYSIS_ANSWERS.create(page)(view);

/**
 * An answer with its drawing read: the values handed to the renderer, each
 * written as the chart writes it.
 */
function read(answer) {
	if (!answer.draw) return answer;
	asked = null;
	const markup = answer.draw(SIZE);
	const { kind, chart, size } = asked;
	assert.equal(markup, asked.markup);
	// The donut has a size of its own.
	if (kind === 'columns') assert.equal(size, SIZE);
	const drawing = {
		kind,
		label: chart.label,
		head: chart.head,
		valuesLabel: chart.valuesLabel,
		points: chart.points.map(({ name, value }) => [name, value]),
		written: chart.points.map(({ value }) => chart.format(value))
	};
	if (chart.axis) drawing.axis = chart.axis(7);
	if (chart.share) drawing.share = chart.share(0.25);
	for (const key of ['every', 'ordered', 'target'])
		if (chart[key] !== undefined) drawing[key] = chart[key];
	return { ...answer, draw: drawing };
}

const answered = (page, view) => read(answerOf(page, view));

/** The drawing of a chart of named values, as most views ask for it. */
function columns(label, head, points, write, more = {}) {
	return {
		kind: 'columns',
		label,
		head,
		valuesLabel: 'common.chart_values',
		points,
		written: points.map(([, value]) => write(value)),
		...more
	};
}

const layoutHead = (label) => [T('table.layout'), label];
const whole = (v) => format(v, 0);
const one = (v) => format(v, 1);
const share = (v) => percent(v, 1);

module.exports = {
	say,
	T,
	percent,
	metricName,
	result,
	marked,
	pageOf,
	answerOf,
	answered,
	columns,
	layoutHead,
	whole,
	one,
	share
};
