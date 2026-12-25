// tools/test/ui-pages/scripts/activity_maps-drawings.test.cjs

/**
 * ==============================================================================
 * MODULE: Activity Maps Drawings
 * DESCRIPTION:
 * Pins the calendar of the last year and the hours of the week: tints, cells,
 * labels, tooltips, the card around them and where a wide year starts scrolled.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const FILES = ['dom_utils.js', 'metrics_calendar.js', 'metrics_numbers.js', 'activity_maps.js'];

/**
 * A page holding the maps, on a given day.
 * @param {number[]} [today] Year, month from zero, day, in local time.
 */
function page(today = [2026, 2, 4]) {
	const asked = [];
	const context = vm.createContext(
		withMutant({
			window: {
				_i18n_locale: 'en-GB',
				ErgoptiChartValues: {
					markup(id, tips) {
						asked.push([id, tips]);
						return { attribute: ' data-v="1"', html: '<v/>' };
					}
				}
			},
			document: { dir: 'ltr' },
			_t: (key) => `t(${key})`
		})
	);
	// The clock stands still; every other date is built as written.
	vm.runInContext(
		`Date = class extends Date {
			constructor(...args) {
				if (args.length) super(...args);
				else super(${today.join(', ')}, 12);
			}
		};`,
		context
	);
	for (const file of FILES)
		vm.runInContext(fs.readFileSync(path.join(repoPaths.abs('lab.ui'), file), 'utf8'), context);
	return { context, asked };
}

const { context, asked } = page();

// ===== Tints =====

for (const [value, most, tint] of [
	[0, 36, 'heat-none'],
	[-1, 36, 'heat-none'],
	[undefined, 36, 'heat-none'],
	[1, 36, 'heat-1'],
	[1.01, 36, 'heat-2'],
	[9, 36, 'heat-3'],
	[36, 36, 'heat-6'],
	[100, 36, 'heat-6'],
	[0.5, 1, 'heat-5']
])
	assert.equal(context.heat_step(value, most), tint, `${value} of ${most}`);

assert.equal(
	context.map_cell(1, 2, 3, 4, 'heat-1', '<w>'),
	'<rect x="1" y="2" width="3" height="4" rx="2" class="heat-1"><title>&lt;w&gt;</title></rect>'
);
assert.equal(
	context.map_label(1, 2, '<w>'),
	'<text x="1" y="2" text-anchor="start">&lt;w&gt;</text>'
);
assert.equal(context.map_label(1, 2, 'w', 'end'), '<text x="1" y="2" text-anchor="end">w</text>');

// ===== Card =====

const container = {};
const drawing = { width: 10, height: 20, marks: '<m/>', tips: ['a'] };
context.write_map(container, { id: 'm', title: '<T>' }, drawing);
assert.equal(
	container.innerHTML,
	'<figure class="page-card is-drawing"><figcaption><h3 id="m_caption">&lt;T&gt;</h3></figcaption>' +
		'<svg viewBox="0 0 10 20" role="img" aria-labelledby="m_caption" data-v="1"><m/></svg><v/></figure>'
);
assert.deepEqual(asked, [['m_values', drawing.tips]]);
context.write_map(
	container,
	{ id: 'm', title: 'T', subtitle: '<S>', note: '<N>', actions: '<a></a>' },
	drawing
);
assert.ok(
	container.innerHTML.startsWith(
		'<figure class="page-card is-drawing"><figcaption><h3 id="m_caption">T <small>— &lt;S&gt;</small></h3><p>&lt;N&gt;</p><a></a></figcaption><svg '
	),
	container.innerHTML
);

context.write_map(container, { id: 'm', title: 'T', note: 'N', from: ' data-from="x"' }, drawing);
assert.ok(container.innerHTML.includes('<p data-from="x">N</p>'), 'the note says its source');

// ===== Calendar =====

const count = (value) => `${value}<c>`;
// The punctuation of a date varies with the ICU release: the contract is the options.
const dayFormat = new Intl.DateTimeFormat('en-GB', {
	weekday: 'long',
	day: 'numeric',
	month: 'long',
	year: 'numeric',
	timeZone: 'UTC'
});
/** A day as a tooltip writes it; `month` counts from zero. */
const day = (year, month, date) => dayFormat.format(Date.UTC(year, month, date));
/** The cells of a drawing: place, tint and words. */
const cells = (marks) =>
	[
		...marks.matchAll(
			/<rect x="(\d+)" y="(\d+)" width="(\d+)" height="(\d+)" rx="2" class="([^"]+)"><title>([^<]*)<\/title><\/rect>/g
		)
	].map((match) => match.slice(1));
/** The labels of a drawing: place, anchor and words. */
const labels = (marks) =>
	[...marks.matchAll(/<text x="(\d+)" y="(\d+)" text-anchor="(\w+)">([^<]*)<\/text>/g)].map(
		(match) => match.slice(1).join(' ')
	);

// Wednesday 4 March 2026: the year starts on Wednesday 5 March 2025.
const year = context.draw_calendar(
	{ '2025-03-04': 1000, '2025-03-05': 4, '2026-03-03': 1, '2026-03-04': 16, '2026-03-05': 1000 },
	count
);
assert.equal(year.width, 823);
assert.equal(year.height, 123);
assert.equal(year.tips.length, 365);
assert.equal(year.tips[0], `${day(2025, 2, 5)} — 4<c>`, 'the first day of the year counts');
assert.equal(year.tips[1], `${day(2025, 2, 6)} — 0<c>`);
assert.equal(year.tips[364], `${day(2026, 2, 4)} — 16<c>`, 'today is the last day');
const drawn = cells(year.marks);
assert.equal(drawn.length, 365);
assert.deepEqual(drawn[0], ['28', '48', '12', '12', 'heat-3', `${day(2025, 2, 5)} — 4&lt;c&gt;`]);
assert.deepEqual(drawn[1].slice(0, 5), ['28', '63', '12', '12', 'heat-none']);
assert.deepEqual(drawn[5].slice(0, 2), ['43', '18'], 'Monday opens the second column');
assert.deepEqual(drawn[363].slice(0, 5), ['808', '33', '12', '12', 'heat-2']);
assert.deepEqual(drawn[364].slice(0, 5), ['808', '48', '12', '12', 'heat-6']);
assert.equal(year.tips.length, drawn.length);

const written = labels(year.marks);
assert.deepEqual(written.slice(0, 3), [
	'0 28 start t(ui_typing.calendar_day_mon)',
	'0 58 start t(ui_typing.calendar_day_wed)',
	'0 88 start t(ui_typing.calendar_day_fri)'
]);
const month = (x, index) => `${x} 12 start t(ui_typing.calendar_month_${index})`;
assert.deepEqual(written.slice(3), [
	month(28, 2),
	month(103, 3),
	month(163, 4),
	month(223, 5),
	month(298, 6),
	month(358, 7),
	month(418, 8),
	month(493, 9),
	month(553, 10),
	month(613, 11),
	month(688, 0),
	month(748, 1),
	month(808, 2)
]);
assert.ok(
	year.marks.startsWith(
		'<text x="0" y="28" text-anchor="start">t(ui_typing.calendar_day_mon)</text><text '
	)
);
assert.ok(!year.marks.includes('Stryker'));

// A year that starts on a Monday, and one that starts on a Sunday.
const monday = page([2026, 2, 2]).context.draw_calendar({}, count);
assert.deepEqual(cells(monday.marks)[0].slice(0, 2), ['28', '18']);
assert.equal(monday.width, 28 + 53 * 15);
assert.ok(cells(monday.marks).every((cell) => cell[4] === 'heat-none'));
const sunday = page([2026, 2, 1]).context.draw_calendar({}, count);
assert.deepEqual(cells(sunday.marks)[0].slice(0, 2), ['28', '108']);
assert.equal(sunday.tips[0], `${day(2025, 2, 2)} — 0<c>`);

// Its first column still belongs to February, which is named like any month.
assert.equal(labels(sunday.marks)[3], month(28, 1));

// ===== Latest weeks =====

const card = (scrollWidth) => ({ firstElementChild: { scrollWidth, scrollLeft: 0 } });
const wide = card(900);
context.show_latest_weeks(wide);
assert.equal(wide.firstElementChild.scrollLeft, 900);
context.document.dir = 'rtl';
const mirrored = card(900);
context.show_latest_weeks(mirrored);
assert.equal(mirrored.firstElementChild.scrollLeft, 0);
context.show_latest_weeks({ firstElementChild: null });

// ===== Hours of the week =====

const days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
assert.equal(
	context.weekday_names().join(),
	days.map((d) => `t(ui_typing.heatmap_day_${d})`).join()
);

const matrix = days.map(() => new Array(24).fill(0));
matrix[0][0] = 1;
matrix[6][23] = 36;
matrix[2][5] = 9;
const week = context.draw_week_hours(matrix, count);
assert.equal(week.width, 616);
assert.equal(week.height, 162);
assert.equal(week.tips.length, 168);
assert.equal(week.tips[0], 't(ui_typing.heatmap_day_mon) 00h — 1<c>');
assert.equal(week.tips[167], 't(ui_typing.heatmap_day_sun) 23h — 36<c>');
const hours = cells(week.marks);
assert.equal(hours.length, 168);
assert.deepEqual(hours[0], [
	'36',
	'18',
	'22',
	'18',
	'heat-1',
	't(ui_typing.heatmap_day_mon) 00h — 1&lt;c&gt;'
]);
assert.deepEqual(hours[2 * 24 + 5].slice(0, 5), ['156', '58', '22', '18', 'heat-3']);
assert.deepEqual(hours[167].slice(0, 5), ['588', '138', '22', '18', 'heat-6']);
assert.equal(hours.filter((cell) => cell[4] === 'heat-none').length, 165);
const axis = [0, 3, 6, 9, 12, 15, 18, 21].map(
	(hour, i) => `${47 + i * 72} 12 middle ${String(hour).padStart(2, '0')}h`
);
assert.deepEqual(labels(week.marks), [
	...axis,
	...days.map((day, row) => `0 ${32 + row * 20} start t(ui_typing.heatmap_day_${day})`)
]);
assert.ok(week.marks.startsWith('<text x="47" '));

console.log('[OK] activity maps drawings');
