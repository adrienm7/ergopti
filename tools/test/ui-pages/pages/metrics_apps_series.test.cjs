// tools/test/ui-pages/pages/metrics_apps_series.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Charts Drawn Test
 * DESCRIPTION:
 * The series, the names and the heads of each chart of the screen time, from data
 * small enough to count by hand.
 *
 * ROOT CAUSE ENCODED:
 * A chart shows no error when a series is under the wrong name, or a day of one
 * millisecond is left out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { recordCharts } = require('../../support/metrics-apps-page.cjs');
const {
	HOUR,
	MINUTE,
	U,
	appOf,
	open,
	pairs,
	plain,
	settings,
	spaced,
	upTo
} = require('../support/metrics_apps_drawn_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-series');

const TYPES = { Work: { time_ms: 3 * HOUR }, Play: { time_ms: HOUR }, None: { time_ms: 0 } };

test('the types: their share, then their days or their hours', () => {
	const { context, evaluate } = open();
	const drawn = recordCharts(context);
	const draw = (period, timeline) => {
		evaluate(`currentPeriod = '${period}'`);
		context.renderTypes({ rich: { by_category: TYPES }, timeline });
		return drawn.timeline_stacked_chart;
	};
	const byDay = draw('week', { '2026-03-02': { Play: HOUR }, '2026-03-01': { Work: 2 * HOUR } });
	assert.deepEqual(pairs(drawn.types_chart), [
		['Work', 3 * HOUR],
		['Play', HOUR]
	]);
	assert.deepEqual(settings(drawn.types_chart), {
		label: `${U}chart_time_by_cat`,
		head: [`${U}col_category`, `${U}col_duration`]
	});
	assert.equal(spaced(drawn.types_chart.share(0.25)), '25 %');
	assert.deepEqual(settings(byDay), {
		id: 'timeline_stacked_chart_values',
		label: `${U}chart_cat_evolution`,
		head: [`${U}col_day`, 'Work', 'Play']
	});
	assert.equal(byDay.valuesLabel, 'common.chart_values');
	assert.deepEqual(
		plain(byDay.points).map(({ name, values }) => [spaced(name), values]),
		[
			['1 mars', [2, 0]],
			['2 mars', [0, 1]]
		]
	);
	assert.equal(spaced(byDay.format(1.5)), '1 h 30');
	const byHour = draw('day', { '09': { Work: 30 * MINUTE } });
	assert.equal(byHour.head[0], 'ui_typing.answer.hour');
	assert.deepEqual(plain(byHour.points)[0].values, [30, 0], 'in minutes under an hour');
	assert.equal(spaced(byHour.points[0].name), '09 h');
});

test('nothing used says so in both cards of the types', () => {
	const { context, html } = open('types_chart', 'timeline_stacked_chart');
	context.renderTypes({ rich: { by_category: {} }, timeline: {} });
	for (const id of ['types_chart', 'timeline_stacked_chart'])
		assert.equal(html(id), `<p class="chart-empty">${U}empty_period</p>`);
});

test('five parts are all named, six are gathered after the fourth', () => {
	const { context } = open();
	const names = (count) =>
		plain(
			context.gatherParts(Object.fromEntries(upTo(count).map((at) => [`p${at}`, 9 - at]))).names
		);
	assert.deepEqual(names(5), ['p0', 'p1', 'p2', 'p3', 'p4']);
	assert.deepEqual(names(6), ['p0', 'p1', 'p2', 'p3', `${U}others`]);
	const parts = context.gatherParts({ a: 1 });
	assert.deepEqual(plain(context.partValues(parts, { a: 1 })), [1], 'a millisecond counts');
});

const DAY = { chars: 100, time_ms: HOUR, active_ms: HOUR / 8, first_min: 61, last_min: 125 };

test('the days: their text, their share of typing, their first and last keys', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	context.renderDailyTrajectories({
		rich: { by_date: { '2026-03-01': DAY, '2026-03-02': { ...DAY, time_ms: 1, active_ms: 1 } } }
	});
	const {
		daily_trio_chart: text,
		daily_active_ratio_chart: share,
		daily_bounds_chart: keys
	} = drawn;
	assert.deepEqual(settings(text), {
		label: 'ui_typing.answer.records_chart',
		head: [`${U}col_day`, `${U}col_chars`],
		ordered: true
	});
	assert.deepEqual(settings(share), {
		label: `${U}col_typing_pct`,
		head: [`${U}col_day`, `${U}col_typing_pct`],
		ordered: true
	});
	assert.deepEqual(pairs(share), [
		['1 mars', 12.5],
		['2 mars', 100]
	]);
	assert.deepEqual([spaced(share.format(12.5)), spaced(share.axis(12.5))], ['12,5 %', '13 %']);
	assert.deepEqual(settings(keys), {
		id: 'daily_bounds_values',
		label: `${U}chart_wake_sleep`,
		head: [`${U}col_day`, `${U}ds_first_key`, `${U}ds_last_key`],
		bounds: [0, 1440],
		ticks: [0, 360, 720, 1080, 1440]
	});
	assert.deepEqual([keys.format(61), keys.axis(125)], ['01:01', '02:05']);
	assert.equal(keys.valuesLabel, 'common.chart_values');
});

test('the share of the time beside the share of the text, for eight applications', () => {
	const { context, html } = open('time_and_text_chart');
	context.renderTimeAndText(null, []);
	assert.equal(html('time_and_text_chart'), `<p class="chart-empty">${U}empty_period</p>`);
	const drawn = recordCharts(context);
	context.renderTimeAndText(
		null,
		upTo(10).map((at) => appOf({ name: `App${at}` }))
	);
	const chart = drawn.time_and_text_chart;
	assert.deepEqual(settings(chart), {
		label: `${U}chart_time_and_text`,
		head: [`${U}col_app`, `${U}share_of_time`, `${U}share_of_text`]
	});
	assert.equal(chart.valuesLabel, 'common.chart_values');
	assert.equal(chart.points.length, 8);
	assert.deepEqual(plain(chart.points)[0], { name: 'App0', values: [10, 10] });
	assert.equal(spaced(chart.format(10)), '10,0 %');
});

test('the speed of each type and of each hour', () => {
	const { context, html } = open('cpm_by_hour_chart');
	context.renderCpmByHourChart({ rich: { by_hour: {} } });
	assert.equal(html('cpm_by_hour_chart'), `<p class="chart-empty">${U}kpi_no_keystrokes</p>`);
	const drawn = recordCharts(context);
	const written = { chars: 30, time_ms: 30 * MINUTE };
	context.renderCpmByCategoryChart({ rich: { by_category: { Work: written } } });
	assert.deepEqual(settings(drawn.cpm_by_category_chart), {
		label: `${U}chart_speed_by_cat`,
		head: [`${U}col_category`, `${U}ds_speed`]
	});
	assert.deepEqual(pairs(drawn.cpm_by_category_chart), [['Work', 1]]);
	context.renderCpmByHourChart({
		rich: { by_hour: { '09': written, 10: { chars: 1, time_ms: 1 } } }
	});
	const chart = drawn.cpm_by_hour_chart;
	assert.deepEqual(settings(chart), {
		label: `${U}chart_speed_by_hour`,
		head: ['ui_typing.answer.hour', `${U}ds_speed`],
		ordered: true
	});
	assert.equal(chart.points.length, 24);
	assert.deepEqual(pairs(chart).slice(8, 11), [
		['08 h', 0],
		['09 h', 1],
		['10 h', MINUTE]
	]);
	assert.deepEqual([spaced(chart.format(1234)), chart.axis(1.4)], ['1 234 a minute', '1']);
});

test('one day hour by hour, under its date', () => {
	const { context, html, elements } = open('day_timeline_container');
	const id = 'day_timeline_container';
	const show = (timeline_day) => context.renderDayTimeline({ rich: { timeline_day } });
	show({ date: '', rows: [] });
	assert.equal(html(id), `<p class="chart-empty">${U}empty_day</p>`);
	const caption = `${U}col_day : 01/03/2026`;
	show({ date: '2026-03-01', rows: [] });
	assert.equal(html(id), `<p class="chart-empty">${caption}</p>`);
	const rows = [
		{ app: 'Mail', hour: '09', ms: HOUR },
		{ app: 'Web', hour: '09', ms: HOUR / 2 },
		{ app: 'Web', hour: '00', ms: HOUR / 2 }
	];
	show({ date: '2026-03-01', rows });
	assert.ok(
		html(id).startsWith(`<p class="chart-caption">${caption}</p><`),
		html(id).slice(0, 200)
	);
	const chart = recordCharts(context);
	show({ date: '2026-03-01', rows });
	const drawn = chart[id];
	assert.deepEqual(settings(drawn), {
		id: `${id}_values`,
		label: `${U}chart_annotated_strip. ${caption}`,
		head: ['ui_typing.answer.hour', 'Mail', 'Web']
	});
	const values = plain(drawn.points).map((point) => point.values);
	assert.deepEqual(
		[values[0], values[1], values[9]],
		[
			[0, 0.5],
			[0, 0],
			[1, 0.5]
		]
	);
	assert.equal(spaced(drawn.points[23].name), '23 h');
	elements.delete(id);
	show({ date: '2026-03-01', rows: [] });
	show({ date: '2026-03-01', rows });
});

run();
