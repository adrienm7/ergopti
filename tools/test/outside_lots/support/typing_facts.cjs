// tools/test/outside_lots/support/typing_facts.cjs

/**
 * ==============================================================================
 * MODULE: Typing Facts
 * DESCRIPTION:
 * The days of the typing page, as the case says them, and the answers it reads.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const { typingPage } = require('./statistics_page.cjs');
const { plain } = require('./page_scripts.cjs');

const NOTHING = { title: 'ui_typing.answer.nothing' };

const page = typingPage();

const { context, elements, read, set } = page;
for (const kind of ['columns', 'line'])
	context.AnswerCharts[kind] = (chart, size) => ({ kind, chart, size });

/** Gives the page what a view reads: fields of its state, then its own variables. */
function given(state, variables = {}) {
	context.__state = { data: {}, time_series: {}, ...state };
	vm.runInContext('Object.assign(app_state, __state)', context);
	set(variables);
}

/** The answer of a view, its drawing asked for. */
function answer(view) {
	const { draw, ...said } = context.typing_answer(view);
	const texts = Object.fromEntries(Object.entries(said).map(([name, text]) => [name, read(text)]));
	if (!draw) return texts;
	const { kind, chart, size } = draw('the size');
	assert.equal(size, 'the size');
	const { points, format, axis, head, label, valuesLabel, smooth, marks, bounds, ...more } = chart;
	assert.equal(read(valuesLabel), 'common.chart_values');
	return {
		...texts,
		drawing: {
			kind,
			label: read(label),
			head: plain(head).map(read),
			points: plain(points).map(({ name, value }) => [read(name), value]),
			format: read(format(12.34)),
			...(axis && { axis: read(axis(12.34)) }),
			...plain(more)
		}
	};
}

const t = (key) => ['ui_typing', key].join('.');

const a = (key) => t(`answer.${key}`);

const day = (values) => ({ chars: 0, daily_chars: 0, wpm_chars: 0, time_ms: 0, ...values });

const days = (...values) =>
	Object.fromEntries(values.map((value, index) => [`2026-03-0${index + 1}`, day(value)]));

/** The applications the filters leave, day after day. */
const filtered = (...apps) =>
	(context._foreach_filtered_app = (visit) =>
		apps.forEach(([name, app]) => visit(app, '2026-03-01', name)));

module.exports = { NOTHING, a, answer, context, days, elements, filtered, given, read, t };
