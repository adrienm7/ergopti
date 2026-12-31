// tools/test/ui-pages/pages/metrics_apps_maps.test.cjs

/**
 * ==============================================================================
 * MODULE: Screen-Time Maps Drawn Test
 * DESCRIPTION:
 * The place, the tint and the words of each mark of the maps, the boxes and the
 * bands of the screen time.
 *
 * ROOT CAUSE ENCODED:
 * A box drawn beside its axis, or a column one row too far, still looks like a
 * chart. Only its place says it is wrong.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	HOUR,
	MINUTE,
	U,
	open,
	plain,
	spaced,
	upTo
} = require('../support/metrics_apps_drawn_page.cjs');
const { createSuite } = require('../support/mutation-suite.cjs');

const { test, run } = createSuite('metrics-apps-maps');

test('a map offers its two counts, the one chosen pressed', () => {
	const { context, map } = open('hour_weekday_heatmap_container', 'activity_calendar_container');
	const cell = { chars: 5, time_ms: HOUR };
	context._lastAggData = { rich: { hour_weekday: { '00|0': cell, '23|6': cell } } };
	const matrices = [];
	const { draw_week_hours } = context;
	context.draw_week_hours = (matrix, words) => (
		matrices.push(plain(matrix)),
		map.cells.push(words(5)),
		draw_week_hours(matrix, words)
	);
	const choice = (name, mode, key, on) =>
		`<button type="button" class="filter-btn${on ? ' active' : ''}" aria-pressed="${on}" onclick="setMapMode('${name}', '${mode}')">${U}${key}</button>`;
	const choices = (name, mode) =>
		`<p class="mode-group">${choice(name, 'time', 'btn_mode_time', mode === 'time')}${choice(name, 'chars', 'btn_mode_chars', mode === 'chars')}</p>`;
	context.setMapMode('week', 'chars');
	assert.deepEqual(plain(map.words), {
		id: 'hour_weekday',
		title: `${U}chart_hour_weekday`,
		actions: choices('week', 'chars')
	});
	assert.equal(map.cells[0], `5 ${U}col_chars`);
	assert.deepEqual([matrices[0].length, matrices[0][0].length], [7, 24]);
	assert.deepEqual([matrices[0][0][0], matrices[0][6][23], matrices[0][3][3]], [5, 5, 0]);
	context.setMapMode('calendar', 'time');
	assert.deepEqual(plain(map.words), {
		id: 'activity_calendar',
		title: `${U}chart_activity_cal`,
		actions: choices('calendar', 'time')
	});
	assert.equal(spaced(context.mapCount('time', 1)), '1 ms', 'the least time is a time');
});

test('each hour of each day has its place, its tint and its type', () => {
	const { context, map, marks } = open('ribbon_container');
	context.renderRibbon({
		rich: {
			ribbon: {
				'2026-03-08': { 23: { Play: 2 * HOUR } },
				'2026-03-02': {
					'00': { Work: HOUR },
					'01': { Play: HOUR / 4, Work: HOUR / 2 },
					'02': { Play: 1 },
					'03': { Work: HOUR / 5 }
				}
			}
		}
	});
	const { words, drawing, cells, labels } = map;
	assert.deepEqual(plain(words), {
		id: 'ribbon',
		title: `${U}chart_day_strip`,
		note: '1 Play · 2 Work'
	});
	assert.deepEqual([drawing.width, drawing.height], [78 + 24 * 26, 18 + 2 * 22]);
	const [monday, sunday] = ['mon 02/03', 'sun 08/03'].map((day) => `ui_typing.heatmap_day_${day}`);
	const at = (row, column) =>
		cells[row * 24 + column].map((part) => (part.replace ? spaced(part) : part));
	assert.equal(cells.length, 48);
	assert.deepEqual(at(0, 0), [78, 18, 24, 20, 'heat-6', `${monday} · 00h — Work (1 h 00)`]);
	assert.deepEqual(at(0, 1), [104, 18, 24, 20, 'heat-4', `${monday} · 01h — Work (45 min)`]);
	assert.deepEqual(at(0, 2), [130, 18, 24, 20, 'heat-1', `${monday} · 02h — Play (1 ms)`]);
	assert.deepEqual(at(0, 3), [156, 18, 24, 20, 'heat-1', `${monday} · 03h — Work (12 min)`]);
	assert.deepEqual(at(0, 4), [182, 18, 24, 20, 'heat-none', `${monday} · 04h — 0`]);
	assert.deepEqual(at(1, 23), [676, 40, 24, 20, 'heat-6', `${sunday} · 23h — Play (2 h 00)`]);
	assert.deepEqual(
		plain(drawing.tips),
		cells.map((cell) => cell[5])
	);
	assert.deepEqual(labels, [
		...[0, 3, 6, 9, 12, 15, 18, 21].map((hour) => [
			78 + hour * 26 + 12,
			12,
			`${String(hour).padStart(2, '0')}h`,
			'middle'
		]),
		[0, 32, monday],
		[0, 54, sunday]
	]);
	const numbers = marks(drawing.marks, 'text').filter((mark) => mark.class);
	assert.deepEqual(numbers[0], { class: 'on-heat-6', x: '90', y: '32', 'text-anchor': 'middle' });
	assert.deepEqual(numbers.at(-1), {
		class: 'on-heat-6',
		x: '688',
		y: '54',
		'text-anchor': 'middle'
	});
	const written = [...drawing.marks.matchAll(/class="on-[^>]*>(\d+)</g)].map(
		([, number]) => number
	);
	assert.deepEqual(written, ['2', '2', '1', '2', '1']);
});

test('a selection without a day says so, and one of many days names no type', () => {
	const { context, map, html } = open('ribbon_container');
	context.renderRibbon({ rich: { ribbon: {} } });
	assert.equal(html('ribbon_container'), `<p class="chart-empty">${U}empty_activity</p>`);
	const days = upTo(32).map((at) => new Date(Date.UTC(2026, 0, 1 + at)).toJSON().slice(0, 10));
	context.renderRibbon({ rich: { ribbon: Object.fromEntries(days.map((day) => [day, {}])) } });
	assert.equal(map.words.note, '');
});

const minutes = (...all) => ({ session_durations: all.map((each) => each * MINUTE) });

test('the sessions as boxes: half of them inside, from the shortest to the longest', () => {
	const { context, html, marks, map } = open('session_boxplot_container');
	const id = 'session_boxplot_container';
	context.renderSessionBoxplots({
		apps: {
			Same: { time_ms: 1, ...minutes(5, 5, 5, 5) },
			Mail: { time_ms: 9, ...minutes(5, 1, 0, 3, 2, 4) },
			Few: { time_ms: 99, ...minutes(1, 2, 3) },
			Idle: { time_ms: 99 }
		}
	});
	const markup = html(id);
	const x = (minute) => 160 + (minute / 5) * 596;
	const near = (mark, expected) => {
		for (const [name, value] of Object.entries(expected))
			assert.ok(
				Math.abs(Number(mark[name]) - value) < 1e-9,
				`${name}: ${mark[name]}, not ${value}`
			);
	};
	const line = (from, to, y1, y2) => ({ x1: x(from), x2: x(to), y1, y2 });
	const lines = marks(markup, 'line');
	[
		line(1, 5, 18, 18),
		line(1, 1, 12, 24),
		line(5, 5, 12, 24),
		line(3, 3, 6, 30),
		line(5, 5, 54, 54)
	].forEach((expected, at) => near(lines[at], expected));
	assert.deepEqual(
		lines.map((mark) => mark.class),
		[undefined, undefined, undefined, 'strong', undefined, undefined, undefined, 'strong']
	);
	const [box, area, thin] = marks(markup, 'rect');
	near(box, { x: x(2), y: 8, width: x(4) - x(2), height: 20, rx: 3 });
	assert.equal(box.class, 'tint-3');
	assert.deepEqual(area, { class: 'tip-area', x: '160', y: '0', width: '600', height: '36' });
	near(thin, { x: x(5), y: 44, width: 2 });
	assert.deepEqual(map.labels, [
		[150, 22, 'Mail', 'end'],
		[150, 58, 'Same', 'end']
	]);
	const [first] = [...markup.matchAll(/<title>(.*?)<\/title>/g)];
	assert.equal(first[1], 'Mail — 5 / 2 min / 3 min / 4 min');
	const [svg] = marks(markup, 'svg');
	assert.deepEqual(
		[svg.class, svg.role, svg['aria-label'], svg.viewBox],
		['box-plot', 'img', `${U}chart_session_durations`, '0 0 760 72']
	);
	assert.ok(markup.endsWith('<p class="chart-caption">0 to 5 min</p>'));
	assert.ok(markup.includes('id="session_boxplot_values"'));
});

test('ten applications at most have a box, and none says why', () => {
	const { context, html, marks } = open('session_boxplot_container');
	const apps = Object.fromEntries(
		upTo(12).map((at) => [`App${at}`, { time_ms: at, ...minutes(1, 2, 3, 4) }])
	);
	context.renderSessionBoxplots({ apps });
	assert.equal(marks(html('session_boxplot_container'), 'rect').length, 20);
	context.renderSessionBoxplots({ apps: {} });
	assert.equal(html('session_boxplot_container'), `<p class="chart-empty">${U}empty_boxplot</p>`);
});

test('a share of a series falls between two of its values', () => {
	const { context } = open();
	assert.equal(context.quantile([10, 20, 30, 40], 0.25), 17.5);
	assert.equal(context.quantile([10, 20, 30, 40], 1), 40);
	assert.equal(context.quantile([10], 0.5), 10);
});

test('the passages as bands, from the busiest application down', () => {
	const { context, html, marks, map } = open('sankey_container');
	const apps = {
		Chat: { switches: { Web: 2 } },
		Mail: { switches: { Notes: 3, Web: 6 } },
		Rare: { switches: { Notes: 0.1 } }
	};
	context.renderSankey({ apps });
	const markup = html('sankey_container');
	const bands = marks(markup, 'path');
	assert.deepEqual(
		bands.map(({ d }) => d),
		[
			'M 212 16 C 280 16, 440 16, 508 16',
			'M 212 16 C 280 16, 440 48, 508 48',
			'M 212 48 C 280 48, 440 16, 508 16',
			'M 212 80 C 280 80, 440 48, 508 48'
		]
	);
	assert.deepEqual(
		bands.map((band) => Number(band['stroke-width']).toFixed(2)),
		['14.00', '7.00', '4.67', '1.50']
	);
	const node = (x, y) => ({
		class: 'tint-1',
		x: String(x),
		y: String(y),
		width: '12',
		height: '20',
		rx: '3'
	});
	assert.deepEqual(marks(markup, 'rect'), [
		...[6, 38, 70].map((y) => node(200, y)),
		...[6, 38].map((y) => node(508, y))
	]);
	assert.deepEqual(map.labels, [
		[194, 20, 'Mail', 'end'],
		[194, 52, 'Chat', 'end'],
		[194, 84, 'Rare', 'end'],
		[526, 20, 'Web', 'start'],
		[526, 52, 'Notes', 'start']
	]);
	const [svg] = marks(markup, 'svg');
	assert.deepEqual(
		[svg.class, svg.role, svg['aria-label'], svg.viewBox],
		['flows', 'img', `${U}chart_app_switches`, '0 0 720 96']
	);
	assert.ok(markup.includes('<title>Mail → Web (6)</title>'));
	assert.ok(markup.includes('id="sankey_values"'));
	const many = { Mail: { switches: Object.fromEntries(upTo(20).map((at) => [`App${at}`, 1])) } };
	context.renderSankey({ apps: many });
	assert.equal(marks(html('sankey_container'), 'path').length, 18);
	context.renderSankey({ apps: {} });
	assert.equal(html('sankey_container'), `<p class="chart-empty">${U}empty_switches</p>`);
});

run();
