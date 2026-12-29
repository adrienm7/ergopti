// tools/test/test-mutation-metrics-figures-answer-parts.cjs

/**
 * ==============================================================================
 * MODULE: Parts Of The Metrics Answers
 * DESCRIPTION:
 * The real metrics_answer_parts.js names days, fills sentences, tells a trend
 * only when the series moves more than it wobbles, and gives the line and the
 * columns their points, bounds, smoothed week and month names.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const context = vm.createContext({
	_i18n_locale: 'fr',
	_t: (key) => `«${key}»`,
	AnswerCharts: {
		line: (chart, size) => ({ kind: 'line', chart, size }),
		columns: (chart, size) => ({ kind: 'columns', chart, size })
	}
});
context.window = context;
for (const file of ['metrics_calendar.js', 'metrics_numbers.js', 'metrics_answer_parts.js'])
	vm.runInContext(fs.readFileSync(shared('ui', file), 'utf8'), context, { filename: file });

const plain = (text) => text.replace(/[\u00A0\u202F]/g, ' ');
/** Values of the page's realm, as plain ones of this one. */
const own = (value) => JSON.parse(JSON.stringify(value));

// A day is written short, on the recorded date whatever the machine's zone.
assert.equal(context.answer_date('2026-03-09'), '9 mars');
assert.equal(context.answer_date('2026-03-09', { month: 'long' }), 'mars');

const named = (days) => context.answer_day_names(days)(days[0]);
assert.equal(named(['2026-03-09']), '9 mars');
assert.equal(named(['2025-03-09', '2026-03-08']), '9 mars', 'the same day is not there twice');
assert.equal(named(['2025-03-09', '2026-03-09']), '9 mars 2025');
assert.equal(named(['2024-03-09', '2025-01-01', '2026-03-09']), '9 mars 2024');
assert.equal(context.answer_day_names([])('2026-03-09'), '9 mars');

assert.equal(
	context.answer_fill('{a} puis {b}, encore {a}', { a: 'un', b: 2 }),
	'un puis 2, encore un'
);
assert.equal(context.answer_fill('{a}', {}), '{a}');
const call = (name) => vm.runInContext(name, context);
assert.equal(call('answer_mean')([1, 2, 6]), 3);
assert.equal(plain(call('answer_count')(1234.4)), '1 234');

const series = (values) =>
	values.map((value, i) => ({ day: `2026-03-${String(i + 1).padStart(2, '0')}`, value }));
const trend = (values) => own(context.answer_trend(series(values)));
assert.equal(trend([1, 2, 3, 4, 5]), null, 'five days tell no trend');
assert.deepEqual(trend([1, 2, 3, 4, 5, 6]), { before: 1.5, after: 5.5 });
assert.deepEqual(trend([6, 5, 4, 3, 2, 1]), { before: 5.5, after: 1.5 });
assert.equal(trend([10, 20, 10, 20, 11, 21]), null, 'a wobble is no trend');
// A change equal to the usual step from a day to the next is no trend either.
assert.equal(trend([0, 2, 4, 1, 2, 4]), null);
// The thirds of eight days hold two days each.
assert.deepEqual(trend([0, 2, 5, 5, 5, 5, 8, 10]), { before: 1, after: 9 });
assert.deepEqual(trend([4, 4, 9, 9, 9, 9, 12, 12]), { before: 4, after: 12 });

/** The chart a line hands to the drawing. */
const line = (days, format = String) => {
	const drawn = context.answer_line(days, 'Vitesse', 'mots', format)({ width: 600 });
	assert.equal(drawn.kind, 'line');
	assert.deepEqual(own(drawn.size), { width: 600 });
	return drawn.chart;
};
const format = (value) => `${value} mots`;
const chart = line(
	[
		{ day: '2026-02-27', value: 10 },
		{ day: '2026-02-28', value: 20 },
		{ day: '2026-03-01', value: 30 },
		{ day: '2026-03-02', value: 40 },
		{ day: '2026-04-01', value: 50 },
		{ day: '2026-04-02', value: 60 },
		{ day: '2026-04-03', value: 70 },
		{ day: '2026-04-04', value: 80 },
		{ day: '2026-04-05', value: 90 }
	],
	format
);
assert.equal(chart.label, 'Vitesse');
assert.deepEqual(own(chart.head), ['«ui_typing.answer.day»', 'mots']);
assert.equal(chart.format, format);
assert.equal(chart.valuesLabel, '«common.chart_values»');
assert.deepEqual(own(chart.points.slice(0, 2)), [
	{ name: '27 févr.', value: 10 },
	{ name: '28 févr.', value: 20 }
]);
assert.equal(chart.points.length, 9);
assert.equal(plain(chart.axis(1234.6)), '1 235');
// The line averages the last seven days, fewer at the start.
assert.deepEqual(own(chart.smooth), [10, 15, 20, 25, 30, 35, 40, 50, 60]);
assert.deepEqual(own(chart.marks), [
	{ index: 0, name: 'févr.' },
	{ index: 2, name: 'mars' },
	{ index: 4, name: 'avr.' }
]);

assert.equal(
	line([
		{ day: '2025-03-01', value: 1 },
		{ day: '2026-03-02', value: 2 }
	]).points[0].name,
	'1 mars 2025',
	'a line over more than a year names the years'
);

// The bounds leave room around the values, on round figures, never below zero.
for (const [values, bounds] of [
	[
		[100, 200],
		[0, 300]
	],
	[
		[1000, 1000],
		[990, 1010]
	],
	[
		[3, 3],
		[2, 4]
	],
	[
		[0, 0],
		[0, 1]
	],
	[
		[0, 1000],
		[0, 2000]
	],
	[
		[500, 560],
		[490, 570]
	],
	[
		[5000, 5010],
		[4940, 5070]
	],
	[
		[40, 40.2],
		[39, 41]
	],
	[
		[20, 100],
		[0, 120]
	],
	[
		[1000, 1080],
		[980, 1100]
	]
])
	assert.deepEqual(own(line(series(values)).bounds), bounds, `bounds of ${values}`);

const points = [{ name: 'a', value: 1 }];
const columns = context.answer_columns(points, 'Frappes', ['x', 'y'], format, { unit: 'u' })(12);
assert.equal(columns.kind, 'columns');
assert.equal(columns.size, 12);
assert.equal(columns.chart.points, points);
assert.equal(columns.chart.label, 'Frappes');
assert.deepEqual(own(columns.chart.head), ['x', 'y']);
assert.equal(columns.chart.format, format);
assert.equal(columns.chart.unit, 'u');
assert.equal(columns.chart.valuesLabel, '«common.chart_values»');

console.log('PASS parts of the metrics answers');
