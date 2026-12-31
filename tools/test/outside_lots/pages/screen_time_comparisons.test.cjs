// tools/test/outside_lots/pages/screen_time_comparisons.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen Time Comparisons Test
 * DESCRIPTION:
 * What the page of the screen time draws to compare: the sessions, the tables, the
 * applications, the speeds, the passages from one to another and two periods.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { read } = require('../support/statistics_page.cjs');
const { HOUR, MINUTE, empty, open, rich } = require('../support/screen_time_cards.cjs');

const appRow = (more) => ({
	name: '<Mail>',
	category: '<Work>',
	score: 2,
	timeMs: HOUR,
	typingShare: 12.5,
	density: 40,
	sessions: 3,
	latencyMs: 120,
	hotstringShare: 5,
	fingerStreak: 7,
	holdMs: 80,
	destinations: [
		['Web', 2],
		['Chat', 1]
	],
	...more
});

test('the boxes of the sessions hold the half of them that is in the middle', () => {
	const { context, html } = open('session_boxplot_container');
	const id = 'session_boxplot_container';
	context.ErgoptiChartValues.markup = (name, tips) => ({
		attribute: ` data-values="${name}"`,
		html: tips.map((tip) => `[${tip}]`).join('')
	});
	const minutes = (...values) => values.map((value) => value * MINUTE);
	const apps = {
		Few: { time_ms: 9 * HOUR, session_durations: minutes(1, 2, 3, 0, -1) },
		'<Mail>': { time_ms: HOUR, session_durations: minutes(50, 10, 20, 30, 40) },
		Web: { time_ms: 2 * HOUR, session_durations: minutes(100, 100, 100, 100) },
		None: { time_ms: HOUR }
	};
	context.renderSessionBoxplots(rich({}, apps));
	const markup = html(id);
	assert.match(
		markup,
		/^<svg class="box-plot" role="img" aria-label="ui_apps\.chart_session_durations" data-values="session_boxplot_values" viewBox="0 0 760 72">/
	);
	assert.ok(markup.endsWith('<p class="chart-caption">ui_apps.boxplot_scale max=1 h 40</p>'));
	assert.ok(markup.includes('[<Mail> — ui_apps.boxplot_tip n=5 med=30 min q1=20 min q3=40 min]'));
	assert.ok(markup.indexOf('Web') < markup.indexOf('Mail'), 'the most used application is first');
	// The scale: 596 wide for the longest session, from x = 160.
	const x = (minute) => 160 + (minute / 100) * 596;
	const lines = [
		...markup.matchAll(
			/<line( class="strong")? x1="([\d.]+)" x2="([\d.]+)" y1="([\d.]+)" y2="([\d.]+)"\/>/g
		)
	]
		.map(([, strong, ...places]) => [Boolean(strong), ...places.map(Number)])
		.slice(4);
	assert.deepEqual(
		lines.map(([strong, ...places]) => [
			strong,
			...places.map((place) => Math.round(place * 10) / 10)
		]),
		[
			[false, x(10), x(50), 54, 54],
			[false, x(10), x(10), 48, 60],
			[false, x(50), x(50), 48, 60],
			[true, x(30), x(30), 42, 66]
		].map(([strong, ...places]) => [strong, ...places.map((place) => Math.round(place * 10) / 10)])
	);
	const boxes = [
		...markup.matchAll(
			/<rect class="tint-3" x="([\d.]+)" y="([\d.]+)" width="([\d.]+)" height="20" rx="3"\/>/g
		)
	];
	assert.deepEqual(
		boxes.map(([, ...places]) => places.map((place) => Math.round(place * 10) / 10)),
		[[756, 8, 2], [x(20), 44, x(40) - x(20)].map((place) => Math.round(place * 10) / 10)],
		'a box is never thinner than two'
	);
	assert.match(
		markup,
		/<rect class="tip-area" x="160" y="36" width="600" height="36"><title>&lt;Mail&gt; — ui_apps\.boxplot_tip/
	);
	assert.match(markup, /<text[^>]* x="150" y="58"[^>]*>&lt;Mail&gt;<\/text>/);

	const many = Object.fromEntries(
		Array.from({ length: 12 }, (_, index) => [
			`App ${index}`,
			{ time_ms: index, session_durations: minutes(1, 1, 1, 1) }
		])
	);
	context.renderSessionBoxplots(rich({}, many));
	assert.match(html(id), /viewBox="0 0 760 360"/, 'ten applications at most');
	context.renderSessionBoxplots(rich({}, { Few: apps.Few }));
	assert.equal(html(id), empty('ui_apps.empty_boxplot'));
});

test('a value between two sessions is read between them', () => {
	const { context } = open();
	assert.equal(context.quantile([10, 20, 30, 40], 0.25), 17.5);
	assert.equal(context.quantile([10, 20, 30, 40], 0.5), 25);
	assert.equal(context.quantile([10, 20, 30, 40], 1), 40);
	assert.equal(context.quantile([10], 0.5), 10);
});

test('the tables write their figures at the right, and say when they are empty', () => {
	const ids = ['top_days_tbody', 'top_sessions_tbody', 'top_windows_tbody', 'app_pairs_tbody'];
	const { context, table, html } = open(...ids);
	const day = { chars: 1200, time_ms: HOUR, switches: '3', sessions: 2 };
	context.renderTopDaysTable(rich({ by_date: { '2026-03-01': day } }));
	assert.deepEqual(table('top_days_tbody'), {
		rows: [['01/03/2026', '1 200', '1 h 00', '3', '2']],
		figures: [false, true, true, true, true]
	});
	const session = { date: '2026-03-01', app: '<Mail>', ms: HOUR, chars: 1200 };
	context.renderTopSessionsTable(rich({ sessions: { rows: [session] } }));
	assert.deepEqual(table('top_sessions_tbody'), {
		rows: [['01/03/2026', '&lt;Mail&gt;', '1 h 00', '1 200']],
		figures: [false, false, true, true]
	});
	context.renderTopWindowsTable(
		rich({}, { '<Mail>': { win_titles: { '<Inbox>': { c: 1200, ms: HOUR } } } })
	);
	assert.deepEqual(table('top_windows_tbody'), {
		rows: [['&lt;Inbox&gt;', '&lt;Mail&gt;', '1 200', '1 h 00']],
		figures: [false, false, true, true]
	});
	context.renderAppPairsTable(rich({}, { '<Mail>': { switches: { '<Web>': 3, Chat: 1 } } }));
	assert.deepEqual(table('app_pairs_tbody'), {
		rows: [
			['&lt;Mail&gt;', '&lt;Web&gt;', '3', '75,0 %'],
			['&lt;Mail&gt;', 'Chat', '1', '25,0 %']
		],
		figures: [false, false, true, true]
	});
	const none = (key) => `<tr><td colspan="8" class="chart-empty">${key}</td></tr>`;
	const nothing = rich({ by_date: {}, sessions: { rows: [] } });
	for (const [render, id, key] of [
		['renderTopDaysTable', 'top_days_tbody', 'ui_apps.empty_days'],
		['renderTopSessionsTable', 'top_sessions_tbody', 'ui_apps.empty_sessions'],
		['renderTopWindowsTable', 'top_windows_tbody', 'ui_apps.empty_windows'],
		['renderAppPairsTable', 'app_pairs_tbody', 'ui_apps.empty_app_switches']
	]) {
		context[render](nothing);
		assert.equal(html(id), none(key));
	}
});

test('a table keeps the first of a long list', () => {
	const { context, table } = open(
		'top_days_tbody',
		'top_sessions_tbody',
		'top_windows_tbody',
		'app_pairs_tbody'
	);
	const names = Array.from({ length: 40 }, (_, index) => String(index + 10));
	const by = (value) => Object.fromEntries(names.map((name) => [name, value(Number(name))]));
	const days = Object.fromEntries(
		names.map((_, index) => [
			new Date(Date.UTC(2026, 0, 1 + index)).toJSON().slice(0, 10),
			{ chars: index, time_ms: 0 }
		])
	);
	context.renderTopDaysTable(rich({ by_date: days }));
	assert.equal(table('top_days_tbody').rows.length, 20);
	const rows = names.map((app) => ({ date: '2026-03-01', app, ms: Number(app), chars: 0 }));
	context.renderTopSessionsTable(rich({ sessions: { rows } }));
	assert.equal(table('top_sessions_tbody').rows.length, 30);
	context.renderTopWindowsTable(rich({}, { Mail: { win_titles: by((c) => ({ c })) } }));
	assert.equal(table('top_windows_tbody').rows.length, 30);
	context.renderAppPairsTable(rich({}, { Mail: { switches: by((count) => count) } }));
	assert.equal(table('app_pairs_tbody').rows.length, 30);
});

test('the row of an application gives its figures, a dash where nothing was measured', () => {
	const { context, elements, set } = open();
	const body = elements.get('apps-tbody');
	const cells = () =>
		body.children.map((row) =>
			row.children.map((cell) => [cell.className, read(cell.innerHTML || cell.textContent)])
		);
	set({ appIcons: { '<Mail>': 'data:"x"' } });
	context.renderAppsTable(null, [appRow()]);
	assert.equal(read(body.children[0].title), 'ui_apps.row_tooltip name=<Mail>');
	assert.deepEqual(cells(), [
		[
			[
				'app-name-cell',
				'<button type="button" class="app-cell-btn app-name-btn"><img class="app-icon" src="data:&quot;x&quot;" alt="" />&lt;Mail&gt;</button>'
			],
			[
				'app-cat-cell',
				'<button type="button" class="app-cell-btn app-cat-btn" title="ui_apps.cat_edit_tooltip">&lt;Work&gt; ✎</button>'
			],
			['app-time-cell num', '1 h 00'],
			['num', '12,5 %'],
			['num', '40'],
			['num', '3'],
			['num', read(context.duration_text(120))],
			['num', '5,0 %'],
			['num', '7'],
			['num', read(context.duration_text(80))],
			['app-dest-cell', 'Web (2), Chat (1)']
		]
	]);
	const none = {
		density: 0,
		sessions: 0,
		latencyMs: null,
		hotstringShare: 0,
		fingerStreak: 0,
		holdMs: null,
		destinations: []
	};
	context.renderAppsTable(null, [appRow({ name: 'toString', ...none })]);
	const [[name, , , , ...figures]] = cells();
	assert.ok(!name[1].includes('<img'), 'an application without an icon shows none');
	assert.deepEqual(
		figures.map(([, text]) => text),
		Array(7).fill('—')
	);
	context.renderAppsTable(null, [appRow({ latencyMs: 0, holdMs: 0 })]);
	assert.notEqual(cells()[0][6][1], '—', 'a measured zero is a figure');
	context.renderAppsTable(null, []);
	assert.equal(
		read(body.innerHTML),
		'<tr><td colspan="11" class="chart-empty">ui_apps.empty_period</td></tr>'
	);
});

test('time and text are compared for the first applications', () => {
	const { context, chart, html } = open('time_and_text_chart');
	const apps = Array.from({ length: 10 }, (_, index) => ({
		name: `App ${index}`,
		timeMs: 1,
		chars: 1
	}));
	context.renderTimeAndText(null, apps);
	const drawn = chart('time_and_text_chart');
	assert.deepEqual(
		[drawn.kind, drawn.label, drawn.head, drawn.points.length, drawn.points[0]],
		[
			'pairs',
			'ui_apps.chart_time_and_text',
			['ui_apps.col_app', 'ui_apps.share_of_time', 'ui_apps.share_of_text'],
			8,
			['App 0', [10, 10]]
		]
	);
	assert.equal(drawn.format(12.5), '12,5 %');
	assert.deepEqual(drawn.size, { width: 600, height: 190 });
	context.renderTimeAndText(null, []);
	assert.equal(html('time_and_text_chart'), empty('ui_apps.empty_period'));
});

test('a speed is the text of a minute on screen, by type and by hour', () => {
	const { context, chart, html } = open('cpm_by_category_chart', 'cpm_by_hour_chart');
	const typed = (chars, minutes) => ({ chars, time_ms: minutes * MINUTE });
	context.renderCpmByCategoryChart(
		rich({ by_category: { Slow: typed(10, 1), Fast: typed(60, 2), Mute: typed(0, 1) } })
	);
	const types = chart('cpm_by_category_chart');
	assert.deepEqual(
		[types.kind, types.label, types.head, types.points, types.ordered],
		[
			'columns',
			'ui_apps.chart_speed_by_cat',
			['ui_apps.col_category', 'ui_apps.ds_speed'],
			[
				['Fast', 30],
				['Slow', 10]
			],
			undefined
		]
	);
	assert.deepEqual([types.format(1200), types.axis(1200)], ['ui_apps.value_cpm n=1 200', '1 200']);
	assert.deepEqual(types.size, { width: 600, height: 190 });
	context.renderCpmByHourChart(rich({ by_hour: { '09': typed(60, 2), 10: typed(5, 0) } }));
	const hours = chart('cpm_by_hour_chart');
	assert.deepEqual(
		[
			hours.label,
			hours.head[0],
			hours.points.length,
			hours.points[9],
			hours.points[10],
			hours.ordered
		],
		['ui_apps.chart_speed_by_hour', 'ui_typing.answer.hour', 24, ['09 h', 30], ['10 h', 0], true]
	);
	context.renderCpmByHourChart(rich({ by_hour: { '09': typed(0, 2) } }));
	assert.equal(html('cpm_by_hour_chart'), empty('ui_apps.kpi_no_keystrokes'));
	context.renderCpmByCategoryChart(rich({ by_category: {} }));
	assert.equal(html('cpm_by_category_chart'), empty('ui_apps.kpi_no_keystrokes'));
});

test('a band goes from one application to another, as thick as its passages are many', () => {
	const { context, html } = open('sankey_container');
	context.ErgoptiChartValues.markup = (name, words) => ({
		attribute: ` data-values="${name}"`,
		html: words.map((word) => `[${word}]`).join('')
	});
	const apps = {
		Mail: { switches: { Web: 8, '<Chat>': 2 } },
		Web: { switches: { Mail: 4, '<Chat>': 0.4 } }
	};
	context.renderSankey(rich({}, apps));
	const markup = html('sankey_container');
	assert.match(
		markup,
		/^<svg class="flows" role="img" aria-label="ui_apps\.chart_app_switches" data-values="sankey_values" viewBox="0 0 720 96">/
	);
	assert.ok(
		markup.endsWith('</svg>[Mail → Web (8)][Web → Mail (4)][Mail → <Chat> (2)][Web → <Chat> (0.4)]')
	);
	const bands = [
		...markup.matchAll(
			/<path class="flow" d="([^"]*)" stroke-width="([\d.]+)"><title>([^<]*)<\/title><\/path>/g
		)
	];
	assert.deepEqual(
		bands.map(([, , ...words]) => words),
		[
			['14', 'Mail → Web (8)'],
			['7', 'Web → Mail (4)'],
			['3.5', 'Mail → &lt;Chat&gt; (2)'],
			['1.5', 'Web → &lt;Chat&gt; (0.4)']
		]
	);
	assert.equal(bands[1][1], 'M 212 48 C 280 48, 440 48, 508 48');
	assert.equal(bands[2][1], 'M 212 16 C 280 16, 440 80, 508 80');
	const nodes = [
		...markup.matchAll(/<rect class="tint-1" x="(\d+)" y="(\d+)" width="12" height="20" rx="3"\/>/g)
	];
	assert.deepEqual(
		nodes.map(([, ...places]) => places.map(Number)),
		[
			[200, 6],
			[200, 38],
			[508, 6],
			[508, 38],
			[508, 70]
		]
	);
	const names = [...markup.matchAll(/<text([^>]*)>([^<]*)<\/text>/g)].map(([, given, text]) => [
		text,
		...['x', 'y', 'text-anchor'].map((name) => new RegExp(` ${name}="([^"]*)"`).exec(given)[1])
	]);
	assert.deepEqual(names, [
		['Mail', '194', '20', 'end'],
		['Web', '194', '52', 'end'],
		['Web', '526', '20', 'start'],
		['Mail', '526', '52', 'start'],
		['&lt;Chat&gt;', '526', '84', 'start']
	]);
	const many = Object.fromEntries(
		Array.from({ length: 25 }, (_, index) => [`App ${index}`, index + 1])
	);
	context.renderSankey(rich({}, { Mail: { switches: many } }));
	assert.equal(html('sankey_container').match(/<path/g).length, 18);
	context.renderSankey(rich({}, {}));
	assert.equal(html('sankey_container'), empty('ui_apps.empty_switches'));
});

test('two periods are compared figure by figure', () => {
	const { context, elements, table, set } = open('compare-panel', 'compare-window', 'compare-rows');
	const period = (apps, focus_ms, active_ms, chars, count, switches) => ({
		apps: { Mail: { switches: { Web: switches } } },
		ranked: apps,
		rich: { time: { focus_ms, active_ms }, typing: { chars }, sessions: { count } }
	});
	context.rankApps = (data) => data.ranked;
	const before = period([{ score: 2, timeMs: HOUR }], HOUR, HOUR, 1000, 4, 0);
	const now = period(
		[
			{ score: 2, timeMs: HOUR },
			{ score: 0, timeMs: 3 * HOUR }
		],
		2 * HOUR,
		HOUR,
		500,
		5,
		3
	);
	context.getAggregatedData = () => before;
	set({ currentCompareEnabled: true, currentPeriod: 'week', currentSelectedDate: '2026-03-14' });
	context.renderComparator(now);
	assert.equal(elements.get('compare-panel').hidden, false);
	assert.equal(
		read(elements.get('compare-window').textContent),
		'ui_apps.cmp_window cur=08/03/2026 – 14/03/2026 prev=01/03/2026 – 07/03/2026'
	);
	assert.deepEqual(table('compare-rows'), {
		rows: [
			['ui_apps.cmp_focus_time', '2 h 00', '1 h 00', '+1 h 00 (+100 %)'],
			['ui_apps.cmp_active_time', '1 h 00', '1 h 00', '0 min (0 %)'],
			['ui_apps.cmp_chars', '500', '1 000', '−500 (−50 %)'],
			['ui_apps.cmp_switches', '3', '0', '+3'],
			['ui_apps.cmp_sessions', '5', '4', '+1 (+25 %)'],
			['ui_apps.cmp_productivity', '25 %', '100 %', '−75 % (−75 %)']
		],
		figures: [false, true, true, true]
	});
	set({ currentPeriod: 'no such period' });
	context.renderComparator(now);
	assert.equal(read(elements.get('compare-window').textContent), 'ui_apps.empty_comparator');
	assert.deepEqual(table('compare-rows').rows, [['ui_apps.empty_comparator']]);
});

test('the shortest session, the longest one and the name of each box are drawn', () => {
	const { context, html } = open('session_boxplot_container');
	context.renderSessionBoxplots(
		rich({}, { Mail: { time_ms: HOUR, session_durations: [HOUR, 1, MINUTE, MINUTE] } })
	);
	const markup = html('session_boxplot_container');
	assert.match(markup, /n=4/, 'a millisecond is a session');
	assert.match(markup, /boxplot_scale max=1 h 00</, 'the scale ends at the longest');
	assert.match(/<text[^>]*>Mail/.exec(markup)[0], /text-anchor="end"/);
	assert.match(markup, /<\/rect><\/svg>/, 'nothing is written after the boxes');
	const same = { time_ms: HOUR, session_durations: [1, 1, 1, 1] };
	context.renderSessionBoxplots(rich({}, { Mail: same, Web: same }));
	assert.match(html('session_boxplot_container'), /<\/rect><text[^>]*>Web</, 'nor between them');
	// A page without the place draws nothing, whatever there is to draw.
	open().context.renderSessionBoxplots(
		rich({}, { Mail: { time_ms: HOUR, session_durations: [1, 1, 1, 1] } })
	);
});

test('a table has its rows and nothing between them, a day without text after the others', () => {
	const { context, html, table } = open('top_days_tbody', 'top_windows_tbody');
	const day = (chars) => ({ chars, time_ms: 0 });
	const order = (...counts) => {
		context.renderTopDaysTable(
			rich({
				by_date: Object.fromEntries(
					counts.map((chars, index) => [`2026-03-0${index + 1}`, day(chars)])
				)
			})
		);
		return table('top_days_tbody').rows.map(([, chars]) => chars);
	};
	assert.equal(order(undefined, 0.5)[1], '0');
	assert.equal(order(0.5, undefined)[1], '0');
	assert.match(html('top_days_tbody'), /^(?:<tr>(?:<td(?: class="num")?>[^<]*<\/td>)+<\/tr>)+$/);
	context.renderTopWindowsTable(rich({}, { Mail: { win_titles: { Inbox: { c: 1 } } } }));
	assert.equal(table('top_windows_tbody').rows[0][3], read(context.formatDuration(0)));
});

test('the row and the type of an application answer a click', () => {
	const { context, elements, posts } = open();
	const body = elements.get('apps-tbody');
	const { createElement } = context.document;
	const made = [];
	context.document.createElement = (tag) => {
		const listeners = {};
		const node = createElement(tag);
		node.addEventListener = (type, call) => (listeners[type] = call);
		made.push({ tag, listeners });
		return node;
	};
	const opened = [];
	context.openAppDrilldown = (name) => opened.push(name);
	context.renderAppsTable(null, [appRow({ name: 'Mail' })]);
	context.document.createElement = createElement;
	assert.equal(body.innerHTML, '', 'nothing stands before the rows');
	assert.deepEqual(
		made.map(({ tag }) => tag),
		['tr', ...Array(11).fill('td')]
	);
	const before = posts.length;
	let stopped = 0;
	made[2].listeners.click({ stopPropagation: () => (stopped += 1) });
	assert.equal(stopped, 1);
	assert.equal(posts.length, before + 1);
	made[0].listeners.click();
	assert.deepEqual(opened, ['Mail']);
	assert.equal(context.appIcon('none'), '');
});
