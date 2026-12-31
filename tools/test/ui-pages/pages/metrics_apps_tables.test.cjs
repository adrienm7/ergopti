// tools/test/ui-pages/pages/metrics_apps_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Tables Test
 * DESCRIPTION:
 * Every cell of the tables of the screen time, and the two periods compared.
 *
 * ROOT CAUSE ENCODED:
 * A dash where there is a figure, or a change with the wrong sign, is read as the
 * reader's own habit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	HOUR,
	U,
	appOf,
	num,
	open,
	pairs,
	spaced,
	upTo
} = require('../support/metrics_apps_drawn_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-tables');

const emptyRow = (columns, key) =>
	`<tr><td colspan="${columns}" class="chart-empty">${U}${key}</td></tr>`;

test('the days with the most text, twenty at most', () => {
	const { context, table, html } = open('top_days_tbody');
	const show = (by_date) => context.renderTopDaysTable({ rich: { by_date } });
	show({
		'2026-03-01': { chars: 1, time_ms: HOUR },
		'2026-03-02': { chars: 1234, time_ms: 2 * HOUR, switches: 5, sessions: 1234 }
	});
	assert.deepEqual(table('top_days_tbody'), [
		['02/03/2026', num('1 234'), num('2 h 00'), num('5'), num('1 234')],
		['01/03/2026', num('1'), num('1 h 00'), num('0'), num('0')]
	]);
	show(
		Object.fromEntries(upTo(25).map((at) => [`2026-03-${String(at + 1).padStart(2, '0')}`, {}]))
	);
	assert.equal(table('top_days_tbody').length, 20);
	show({});
	assert.equal(html('top_days_tbody'), emptyRow(8, 'empty_days'));
});

test('the longest sessions, thirty at most', () => {
	const { context, table, html } = open('top_sessions_tbody');
	const show = (rows) => context.renderTopSessionsTable({ rich: { sessions: { rows } } });
	const session = (app, ms) => ({ date: '2026-03-01', app, ms, chars: 1234 });
	show([session('Mail', HOUR), session('Web', 2 * HOUR)]);
	assert.deepEqual(table('top_sessions_tbody'), [
		['01/03/2026', 'Web', num('2 h 00'), num('1 234')],
		['01/03/2026', 'Mail', num('1 h 00'), num('1 234')]
	]);
	show(upTo(35).map((at) => session('Mail', at + 1)));
	assert.equal(table('top_sessions_tbody').length, 30);
	show([]);
	assert.equal(html('top_sessions_tbody'), emptyRow(8, 'empty_sessions'));
});

test('the windows and the pairs, thirty at most', () => {
	const { context, table, html } = open('top_windows_tbody', 'app_pairs_tbody');
	context.renderTopWindowsTable({
		apps: { '<Mail>': { win_titles: { '<Inbox>': { c: 1, ms: HOUR }, Seen: {} } } }
	});
	assert.deepEqual(table('top_windows_tbody'), [
		['&lt;Inbox&gt;', '&lt;Mail&gt;', num('1'), num('1 h 00')]
	]);
	context.renderAppPairsTable({
		apps: { '<Mail>': { switches: { '<Web>': 3 } }, Web: { switches: { Mail: 1 } } }
	});
	assert.deepEqual(table('app_pairs_tbody'), [
		['&lt;Mail&gt;', '&lt;Web&gt;', num('3'), num('75,0 %')],
		['Web', 'Mail', num('1'), num('25,0 %')]
	]);
	const many = (of) => Object.fromEntries(upTo(35).map((at) => [`n${at}`, of]));
	context.renderTopWindowsTable({ apps: { Mail: { win_titles: many({ c: 1 }) } } });
	context.renderAppPairsTable({ apps: { Mail: { switches: many(1) } } });
	assert.deepEqual([table('top_windows_tbody').length, table('app_pairs_tbody').length], [30, 30]);
	context.renderTopWindowsTable({ apps: {} });
	context.renderAppPairsTable({ apps: {} });
	assert.equal(html('top_windows_tbody'), emptyRow(8, 'empty_windows'));
	assert.equal(html('app_pairs_tbody'), emptyRow(8, 'empty_app_switches'));
});

/** The rows of the applications: each cell's class and text, or its markup. */
function appRows(context, elements, ...apps) {
	context.renderAppsTable(null, apps);
	return elements
		.get('apps-tbody')
		.children.map((row) =>
			row.children.map((cell) => [cell.className, spaced(cell.innerHTML || cell.textContent)])
		);
}

test('an application has a figure where it has one, a dash elsewhere', () => {
	const { context, elements, evaluate, html } = open();
	evaluate("appIcons = { Mail: 'icon\"1' }");
	const name = (icon, label) =>
		`<button type="button" class="app-cell-btn app-name-btn">${icon}${label}</button>`;
	const type = `<button type="button" class="app-cell-btn app-cat-btn" title="${U}cat_edit_tooltip">Work ✎</button>`;
	const none = { density: 0, sessions: 0, latencyMs: null, hotstringShare: 0, fingerStreak: 0 };
	const [mail, bare] = appRows(
		context,
		elements,
		appOf(),
		appOf({ name: 'toString', ...none, holdMs: null, destinations: [] })
	);
	assert.deepEqual(mail, [
		['app-name-cell', name('<img class="app-icon" src="icon&quot;1" alt="" />', 'Mail')],
		['app-cat-cell', type],
		['app-time-cell num', '1 h 00'],
		['num', '5,0 %'],
		['num', '1 234'],
		['num', '3'],
		['num', '100 ms'],
		['num', '1,0 %'],
		['num', '4'],
		['num', '80 ms'],
		['app-dest-cell', 'Web (2), Chat (1)']
	]);
	assert.equal(bare[0][1], name('', 'toString'), 'no icon of its own');
	assert.deepEqual(
		bare.slice(4).map(([, text]) => text),
		Array(7).fill('—')
	);
	assert.deepEqual(appRows(context, elements), []);
	assert.equal(html('apps-tbody'), emptyRow(11, 'empty_period'));
});

test('a name with a dollar sign is written as it is', () => {
	const { context, elements } = open();
	appRows(context, elements, appOf({ name: "Cash$$ $& $'" }));
	assert.equal(elements.get('apps-tbody').children[0].title, "see Cash$$ $& $'");
});

test('the two periods, figure by figure', () => {
	const { context, evaluate, elements, table } = open(
		'compare-panel',
		'compare-window',
		'compare-rows'
	);
	const period = (focus_ms, active_ms, chars, count, switches) => ({
		apps: { Mail: { time_ms: focus_ms, switches: { Web: switches } } },
		rich: { time: { focus_ms, active_ms }, typing: { chars }, sessions: { count } }
	});
	context.getAppCategory = () => ({ type: 'Work', score: 1 });
	context.getAggregatedData = () => period(HOUR, 2 * HOUR, 1000, 4, 0);
	evaluate(
		"currentCompareEnabled = true; currentPeriod = 'week'; currentSelectedDate = '2026-03-14'"
	);
	context.renderComparator(period(2 * HOUR, HOUR, 1000, 5, 3));
	assert.equal(
		elements.get('compare-window').textContent,
		'08/03/2026 – 14/03/2026 after 01/03/2026 – 07/03/2026'
	);
	assert.equal(elements.get('compare-panel').hidden, false);
	const row = (key, ...figures) => [`${U}cmp_${key}`, ...figures.map(num)];
	assert.deepEqual(table('compare-rows'), [
		row('focus_time', '2 h 00', '1 h 00', '+1 h 00 (+100 %)'),
		row('active_time', '1 h 00', '2 h 00', '−1 h 00 (−50 %)'),
		row('chars', '1 000', '1 000', '0 (0 %)'),
		row('switches', '3', '0', '+3'),
		row('sessions', '5', '4', '+1 (+25 %)'),
		row('productivity', '50 %', '50 %', '0 % (0 %)')
	]);
	context.getAggregatedData = () => period(1, 1, 1, 1, 1);
	context.renderComparator(period(2, 2, 2, 2, 2));
	assert.equal(table('compare-rows')[3][3].num, '+1 (+100 %)', 'one is a figure to compare with');
	evaluate("currentPeriod = 'all'");
	context.renderComparator(period(1, 1, 1, 1, 1));
	assert.equal(elements.get('compare-rows').innerHTML, emptyRow(8, 'empty_comparator'));
});

test('one day is named once', () => {
	const { context } = open();
	assert.equal(context.periodText('2026-03-14', 1), '14/03/2026');
	assert.equal(context.periodText('2026-03-14', 2), '13/03/2026 – 14/03/2026');
});

run();
