// tools/test/ui-pages/pages/metrics_apps_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Cards Edges Test
 * DESCRIPTION:
 * The cards of the screen time with little to show or no place to show it, the
 * order of what ties, and nothing written beside the marks.
 *
 * ROOT CAUSE ENCODED:
 * One card that stops at a missing place takes every card after it away.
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
	num,
	open,
	plain,
	spaced
} = require('../support/metrics_apps_drawn_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-edges');

/** What a drawing writes outside of its titles and its labels. */
const loose = (markup) =>
	markup
		.slice(0, markup.indexOf('</svg>'))
		.replace(/<(title|text)[^>]*>.*?<\/\1>/g, '')
		.replace(/<[^>]+>/g, '');

test('an hour is one word in every language', () => {
	const { context } = open();
	context._i18n_locale = 'en';
	assert.equal(context.hourName(9), '9\u00a0AM');
});

test('a card without its place leaves the others alone', () => {
	const { context, elements, evaluate } = open();
	elements.clear();
	let asked = 0;
	context.getAggregatedData = () => (asked += 1);
	context.drawCard('none', () => assert.fail('nothing to draw in'));
	context.emptyCard('none', 'any');
	context.write_map = () => assert.fail('no map to write');
	for (const card of [
		'renderHourWeekdayHeatmap',
		'renderActivityCalendar',
		'renderRibbon',
		'renderSessionBoxplots',
		'renderSankey',
		'renderComparator'
	])
		context[card](null);
	evaluate('currentCompareEnabled = true');
	context.renderComparator(null);
	assert.equal(asked, 0);
});

test('a card drawn again looks for its values by their tag', () => {
	const { context, elements } = open('one');
	const card = elements.get('one');
	const folds = { before: { open: true }, after: { open: false } };
	card.querySelector = (tag) => (tag === 'details' ? folds[card.innerHTML] : null);
	card.innerHTML = 'before';
	context.drawCard('one', () => 'after');
	assert.equal(folds.after.open, true);
});

test('the parts are ranked whatever their order, and a share is rounded once', () => {
	const { context } = open();
	assert.deepEqual(plain(context.gatherParts({ a: 1, b: 3, c: 2 }).names), ['b', 'c', 'a']);
	const drawn = recordCharts(context);
	context.renderTypes({ rich: { by_category: { Work: { time_ms: 1 } } }, timeline: {} });
	assert.equal(spaced(drawn.types_chart.share(0.75)), '75 %');
});

test('one day alone draws no card of several days', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	context.renderDailyTrajectories({ rich: { by_date: { '2026-03-01': { first_min: 1 } } } });
	assert.deepEqual(Object.keys(drawn), []);
});

test('the maps count characters until another choice, the year shown from its end', () => {
	const { context, map, elements } = open(
		'hour_weekday_heatmap_container',
		'activity_calendar_container'
	);
	const shown = [];
	context.show_latest_weeks = (container) => shown.push(container);
	context.draw_calendar = (_, words) => words(5);
	context.draw_week_hours = (_, words) => words(5);
	context.renderActivityCalendar();
	assert.equal(map.drawing, `5 ${U}col_chars`);
	const pressed = () => /aria-pressed="true"[^>]*>([^<]*)</.exec(map.words.actions)?.[1];
	assert.equal(pressed(), `${U}btn_mode_chars`);
	assert.ok(shown[0] === elements.get('activity_calendar_container'));
	context.renderHourWeekdayHeatmap({ rich: { hour_weekday: {} } });
	assert.deepEqual([map.drawing, pressed()], [`5 ${U}col_chars`, `${U}btn_mode_chars`]);
});

test('a type leads by all its hours, each hour tinted by its share', () => {
	const { context, map } = open('ribbon_container');
	const day = {
		'00': { Play: HOUR },
		'01': { Work: 0.6 * HOUR },
		'02': { Work: 0.6 * HOUR },
		'03': { Work: 0.4 * HOUR }
	};
	context.renderRibbon({ rich: { ribbon: { '2026-03-02': day } } });
	assert.equal(map.words.note, '1 Work · 2 Play');
	assert.deepEqual(
		map.cells.slice(0, 5).map((cell) => cell[4]),
		['heat-6', 'heat-3', 'heat-3', 'heat-2', 'heat-none']
	);
	const { marks } = map.drawing;
	assert.ok(marks.startsWith('<text'));
	assert.equal(loose(`${marks}</svg>`), '', 'nothing beside the marks');
});

test('the longest session is the scale, the least one counts', () => {
	const { context, html } = open('session_boxplot_container');
	const app = (time_ms, ...all) => ({ time_ms, session_durations: all });
	context.renderSessionBoxplots({
		apps: {
			Mail: app(2, 1, 2 * MINUTE, 3 * MINUTE, 10 * MINUTE),
			Web: app(1, MINUTE, MINUTE, MINUTE, MINUTE)
		}
	});
	const markup = html('session_boxplot_container');
	assert.ok(markup.endsWith('<p class="chart-caption">0 to 10 min</p>'));
	assert.ok(markup.includes('<li>Mail — 4 / '), 'its values are a list too');
	assert.equal(loose(markup), '');
});

test('the busiest application is the one with the most passages in all', () => {
	const { context, html, map } = open('sankey_container');
	context.renderSankey({
		apps: { Mail: { switches: { Web: 5 } }, Chat: { switches: { Web: 4, Notes: 3 } } }
	});
	assert.deepEqual(
		map.labels.map(([, y, name]) => [y, name]),
		[
			[20, 'Chat'],
			[52, 'Mail'],
			[20, 'Web'],
			[52, 'Notes']
		]
	);
	assert.equal(loose(html('sankey_container')), '');
});

test('the days without text follow the others, in their own order', () => {
	const { context, table, html } = open('top_days_tbody');
	const day = (more) => ({ time_ms: 0, ...more });
	context.renderTopDaysTable({
		rich: { by_date: { '2026-03-01': day(), '2026-03-02': day(), '2026-03-03': day({ chars: 1 }) } }
	});
	assert.deepEqual(
		table('top_days_tbody').map(([date]) => date),
		['03/03/2026', '01/03/2026', '02/03/2026']
	);
	const cell = (text) => `<td class="num">${text}</td>`;
	const row = (date, chars) =>
		`<tr><td>${date}</td>${[chars, '0 min', '0', '0'].map(cell).join('')}</tr>`;
	assert.equal(
		html('top_days_tbody'),
		row('03/03/2026', 1) + row('01/03/2026', 0) + row('02/03/2026', 0)
	);
});

test('a window without a time has none', () => {
	const { context, table } = open('top_windows_tbody');
	context.renderTopWindowsTable({ apps: { Mail: { win_titles: { Inbox: { c: 1 } } } } });
	assert.deepEqual(table('top_windows_tbody')[0][3], num('0 min'));
});

test('the slowest writing is still a speed', () => {
	const { context } = open();
	const drawn = recordCharts(context);
	context.renderCpmByHourChart({ rich: { by_hour: { '09': { chars: 1, time_ms: HOUR } } } });
	assert.ok(drawn.cpm_by_hour_chart);
});

test('a row of the applications is a table row that answers a click', () => {
	const { context, elements } = open();
	const made = [];
	const create = context.document.createElement;
	context.document.createElement = (tag) => {
		const node = create(tag);
		const heard = [];
		node.addEventListener = (type) => heard.push(type);
		made.push([tag, heard]);
		return node;
	};
	context.renderAppsTable(null, [appOf()]);
	const [row, name, type] = made;
	assert.deepEqual(
		[row, name, type],
		[
			['tr', ['click']],
			['td', []],
			['td', ['click']]
		]
	);
	assert.equal(elements.get('apps-tbody').innerHTML, '', 'no line saying there is none');
});

test('two periods are compared only when it is asked for', () => {
	const { context, evaluate, elements } = open('compare-panel', 'compare-window', 'compare-rows');
	let asked = 0;
	context.getAggregatedData = () => (asked += 1);
	evaluate(
		"currentCompareEnabled = false; currentPeriod = 'week'; currentSelectedDate = '2026-03-14'"
	);
	context.renderComparator(null);
	assert.deepEqual([asked, elements.get('compare-rows').innerHTML], [0, '']);
});

test('passages counted as text are added, not joined', () => {
	const { context, map, table } = open('sankey_container', 'app_pairs_tbody');
	const apps = { Mail: { switches: { Web: '3', Notes: '4' } }, Chat: { switches: { Web: 13 } } };
	context.renderSankey({ apps });
	assert.deepEqual(
		map.labels.slice(0, 2).map(([, , name]) => name),
		['Chat', 'Mail'],
		'thirteen before seven'
	);
	context.renderAppPairsTable({ apps });
	assert.deepEqual(table('app_pairs_tbody')[0], ['Chat', 'Web', num('13'), num('65,0 %')]);
});

test('the least part of a millisecond ranks an application and a type', () => {
	// A time shared out by its characters is no whole number.
	const [less, more] = [0.3, 0.1 + 0.2];
	assert.ok(less < more);
	const { context, map } = open('ribbon_container');
	const drawn = recordCharts(context);
	const rows = [
		{ app: 'Web', hour: '09', ms: less },
		{ app: 'Mail', hour: '09', ms: more }
	];
	context.renderDayTimeline({ rich: { timeline_day: { date: '2026-03-01', rows } } });
	assert.deepEqual(plain(drawn.day_timeline_container.head).slice(1), ['Mail', 'Web']);
	const day = { '09': { Play: less }, 10: { Work: more } };
	context.renderRibbon({ rich: { ribbon: { '2026-03-02': day } } });
	assert.equal(map.words.note, '1 Work · 2 Play');
});

test('the squares are painted over the end of a long date, never under it', () => {
	const { context, map } = open('ribbon_container');
	context.renderRibbon({ rich: { ribbon: { '2026-03-02': {} } } });
	const { marks } = map.drawing;
	assert.ok(marks.indexOf('heatmap_day_mon 02/03</text>') < marks.indexOf('<rect'));
});

run();
