// tools/test/test-mutation-metrics-tools-time-axis.cjs

/**
 * ==============================================================================
 * MODULE: Typing Charts Time Axis Test
 * DESCRIPTION:
 * The hours, minutes and days the typing charts write: the calendar steps of the
 * date adapter across midnight and a clock change, the two-line day labels drawn
 * under the daily charts, and how far apart their dates are.
 * ==============================================================================
 */

'use strict';

// Paris changes its clocks on 2026-03-29 and 2026-10-25.
process.env.TZ = 'Europe/Paris';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');

const DAY = 86400000;
const HOUR = 3600000;
const local = (...args) => new Date(...args).getTime();

/** The real module with its calendar, in a page of the given language. */
function load(locale = 'fr', chart = undefined) {
	const context = vm.createContext({
		Intl,
		app_state: { time_series: {} },
		number_locale: () => locale,
		_t: (key) => `<${key.slice(key.indexOf('.') + 1)}>`,
		...(chart ? { Chart: chart } : {})
	});
	for (const file of [['metrics_calendar.js'], ['metrics_typing', 'time_axis.js']])
		vm.runInContext(fs.readFileSync(shared('ui', ...file), 'utf8'), context);
	context.run = (code) => vm.runInContext(code, context);
	return context;
}

const plain = (value) => JSON.parse(JSON.stringify(value));

// ======= 1/ The calendar steps of the adapter =======

const page = load();
const axis = page.run('TIME_AXIS');
assert.deepEqual(plain(axis.formats()), { minute: 'minute', hour: 'hour' });
assert.equal(axis.parse(null), null, 'a missing value is a gap, not the year 1970');
assert.equal(axis.parse(undefined), null);
assert.equal(axis.parse('1500'), 1500);
assert.equal(axis.parse(0), 0);

const moment = local(2026, 4, 12, 14, 37, 42, 123);
assert.equal(axis.startOf(moment, 'day'), local(2026, 4, 12));
assert.equal(axis.startOf(moment, 'hour'), local(2026, 4, 12, 14));
assert.equal(axis.startOf(moment, 'minute'), local(2026, 4, 12, 14, 37));
assert.equal(axis.startOf(moment, 'second'), local(2026, 4, 12, 14, 37, 42));
assert.throws(() => axis.startOf(moment, 'week'), /time_axis\.js: no start of week/);
assert.equal(axis.endOf(moment, 'day'), local(2026, 4, 13) - 1, 'a day ends before midnight');
assert.equal(axis.endOf(moment, 'hour'), local(2026, 4, 12, 15) - 1);
assert.equal(axis.endOf(moment, 'minute'), local(2026, 4, 12, 14, 38) - 1);
assert.equal(axis.endOf(moment, 'second'), local(2026, 4, 12, 14, 37, 43) - 1);
assert.equal(axis.endOf(local(2026, 2, 29, 12), 'day'), local(2026, 2, 30) - 1, '23-hour day');

assert.equal(axis.add(moment, 250, 'millisecond'), moment + 250);
assert.equal(axis.add(moment, 3, 'second'), moment + 3000);
assert.equal(axis.add(moment, 5, 'minute'), moment + 5 * 60000);
assert.equal(axis.add(moment, 2, 'hour'), moment + 2 * HOUR);
assert.equal(axis.add(moment, -2, 'day'), local(2026, 4, 10, 14, 37, 42, 123));
assert.equal(
	axis.add(local(2026, 2, 28, 12), 1, 'day'),
	local(2026, 2, 29, 12),
	'a day step keeps its hour across the spring clock change'
);
assert.equal(axis.add(local(2026, 9, 24, 12), 1, 'day'), local(2026, 9, 25, 12));
assert.equal(axis.add(local(2026, 4, 12, 23), 2, 'hour'), local(2026, 4, 13, 1), 'across midnight');

for (const [unit, size] of [
	['millisecond', 1],
	['second', 1000],
	['minute', 60000],
	['hour', HOUR],
	['day', DAY]
])
	assert.equal(axis.diff(moment + 3 * size, moment, unit), 3, `three ${unit}s apart`);

assert.equal(axis.format(local(2026, 4, 12, 14, 5), 'minute'), '14:05');
assert.equal(axis.format(local(2026, 4, 12, 14, 5), 'hour'), '14 h');
const english = load('en-US').run('TIME_AXIS');
assert.match(english.format(local(2026, 4, 12, 14, 5), 'minute'), /^2:05\sPM$/);
assert.match(english.format(local(2026, 4, 12, 14, 5), 'hour'), /^2\sPM$/);

// ======= 2/ The dates of the daily axes =======

// A daily value is a UTC midnight: 2026-04-05 is a Sunday, 2026-12-31 a Thursday.
assert.deepEqual(plain(page.run('_format_day_tick')(Date.UTC(2026, 3, 5))), [
	'<day_0>',
	'5 <month_3>'
]);
assert.deepEqual(plain(page.run('_format_day_tick')(Date.UTC(2026, 11, 26))), [
	'<day_6>',
	'26 <month_11>'
]);
const keys = (kind, count) => Array.from({ length: count }, (_, i) => `<${kind}_${i}>`);
assert.deepEqual(plain(page.run('days_fr()')), keys('day', 7), 'every day has its own name');
assert.deepEqual(plain(page.run('months_fr()')), keys('month', 12), 'every month too');

/** The ticks options of a period whose days are given. */
function ticks(days, most) {
	const view = load();
	view.app_state.time_series = Object.fromEntries(days.map((day) => [day, {}]));
	return view.run(most === undefined ? 'day_ticks()' : `day_ticks(${most})`);
}
assert.equal(ticks([]).stepSize, DAY, 'an empty period still steps by a day');
assert.equal(ticks(['2026-05-01']).stepSize, DAY);
assert.equal(ticks(['2026-05-07', '2026-05-01']).stepSize, DAY, '6 days apart: every day');
assert.equal(ticks(['2026-05-08', '2026-05-01']).stepSize, 2 * DAY, '7 days: every other day');
assert.equal(
	ticks(['2026-05-31', '2026-05-12', '2026-05-01']).stepSize,
	5 * DAY,
	'30 days, keys in any order'
);
assert.equal(ticks(['2026-05-01', '2026-05-31'], 3).stepSize, 10 * DAY);
const options = ticks(['2026-05-01']);
assert.equal(options.maxRotation, 0, 'level dates');
assert.equal(options.color, 'transparent', 'the plugin draws them');
assert.equal(options.callback(Date.UTC(2026, 3, 5))[0], '<day_0>');

// ======= 3/ The two lines drawn under a daily chart =======

/**
 * Draws one chart through the plugin and returns what was written.
 * @param {object} [change] - What differs from a plain daily chart.
 */
function draw({ id = 'wpm_chart', scale = {}, color = '#123456', chart } = {}) {
	const Chart = { defaults: { color, font: { family: 'Sans' } } };
	const view = load('fr', Chart);
	const written = [];
	const stack = [];
	const ctx = {
		save: () => stack.push('save'),
		restore: () => stack.push('restore'),
		fillText(text, x, y) {
			written.push({ text, x, y, font: this.font, fill: this.fillStyle });
			assert.equal(this.textAlign, 'center');
			assert.equal(this.textBaseline, 'top');
		}
	};
	const x = {
		type: 'linear',
		top: 100,
		ticks: [{ value: Date.UTC(2026, 3, 5) }, { value: Date.UTC(2026, 3, 6) }],
		options: { ticks: {} },
		getPixelForTick: (index) => 40 + index * 60,
		...scale
	};
	view.run('DAY_TICK_RENDERER').afterDraw(chart ?? { ctx, canvas: { id }, scales: { x } });
	return { written, stack };
}

const drawn = draw();
assert.deepEqual(drawn.written, [
	{ text: '<day_0>', x: 40, y: 104, font: '12px Sans', fill: '#123456' },
	{ text: '5 <month_3>', x: 40, y: 118, font: 'bold 12px Sans', fill: '#123456' },
	{ text: '<day_1>', x: 100, y: 104, font: '12px Sans', fill: '#123456' },
	{ text: '6 <month_3>', x: 100, y: 118, font: 'bold 12px Sans', fill: '#123456' }
]);
assert.deepEqual(drawn.stack, ['save', 'restore'], 'the chart keeps its own drawing state');

const small = draw({ scale: { options: { ticks: { font: { size: 10 }, padding: 0 } } } });
assert.deepEqual(
	small.written.slice(0, 2).map((line) => [line.y, line.font]),
	[
		[101, '10px Sans'],
		[113, 'bold 10px Sans']
	],
	'the sparklines draw smaller, closer to the axis'
);
assert.equal(draw({ scale: { options: {} } }).written[0].y, 104, 'no ticks options at all');
assert.equal(draw({ scale: { options: { ticks: { font: {} } } } }).written[0].font, '12px Sans');
assert.equal(
	draw({ scale: { options: { ticks: { font: '9px Serif' } } } }).written[0].font,
	'12px Sans',
	'a font written as text has no size to read'
);
assert.equal(draw({ color: '' }).written[0].fill, 'rgba(0,0,0,0.6)', 'a readable default ink');

for (const id of [
	'delegation_chart',
	'wpm_chart',
	'precision_chart',
	'hs_sparkline',
	'llm_sparkline'
])
	assert.equal(draw({ id }).written.length, 4, `${id} shows its dates`);
assert.equal(draw({ id: 'hours_chart' }).written.length, 0, 'an hourly chart keeps its labels');
assert.equal(draw({ scale: { type: 'time' } }).written.length, 0);
assert.equal(draw({ scale: { ticks: [] } }).written.length, 0);
assert.equal(draw({ scale: { ticks: undefined } }).written.length, 0);
assert.equal(draw({ chart: { scales: {} } }).written.length, 0, 'a chart without an x axis');
assert.equal(
	draw({ chart: { scales: { x: { type: 'linear' } } } }).written.length,
	0,
	'a chart without a canvas'
);

// ======= 4/ Registration with Chart.js =======

assert.throws(() => load().run('register_chart_parts()'), /Chart\.js is not loaded/);
const registered = [];
let adapter = null;
const parts = load('fr', {
	_adapters: { _date: { override: (value) => (adapter = value) } },
	register: (plugin) => registered.push(plugin.id)
});
parts.run('register_chart_parts()');
assert.equal(adapter, parts.run('TIME_AXIS'));
assert.deepEqual(registered, ['day_tick_renderer']);

console.log('[OK] typing charts time axis: calendar steps and daily labels.');
