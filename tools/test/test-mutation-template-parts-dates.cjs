// tools/test/test-mutation-template-parts-dates.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Dates Behavior
 * DESCRIPTION:
 * The civil-time offsets and the format tokens of hotstring_template_dates.js.
 * The calendar arithmetic is compared, day after day over eight centuries, with
 * the UTC calendar of Node; month ends, leap years, weekdays, week numbers and
 * every token are stated as exact results.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');

const DATES = loadScript('hotstring_template_dates.js', 'HOTSTRING_TEMPLATE_DATES');
const registry = JSON.parse(
	fs.readFileSync(shared('hotstrings/data/template_variables.json'), 'utf8')
);
assert.ok(Object.isFrozen(DATES));

const DAY_MS = 86400000;
const WEEKDAYS = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const civil = (year, month, day, hour = 0, min = 0, sec = 0) => ({
	year,
	month,
	day,
	hour,
	min,
	sec
});
const utc = (time) => {
	const date = new Date(Date.UTC(2000, time.month - 1, time.day, time.hour, time.min, time.sec));
	date.setUTCFullYear(time.year);
	return date;
};
const fromUtc = (date) =>
	civil(
		date.getUTCFullYear(),
		date.getUTCMonth() + 1,
		date.getUTCDate(),
		date.getUTCHours(),
		date.getUTCMinutes(),
		date.getUTCSeconds()
	);
const shift = (time, amount, unit) => DATES.shift(time, [{ amount, unit }]);
const render = (time, format, lang = 'en') =>
	DATES.format(time, DATES.parseFormat(format, registry), registry.locales[lang]);
const pad = (value, width) => String(value).padStart(width, '0');

/** The ISO week of a date: the week of its Thursday, counted from 1 January. */
function isoWeekOf(date) {
	const thursday = new Date(date.getTime() + (3 - ((date.getUTCDay() + 6) % 7)) * DAY_MS);
	const january = new Date(thursday.getTime());
	january.setUTCMonth(0, 1);
	return Math.floor((thursday.getTime() - january.getTime()) / DAY_MS / 7) + 1;
}

/** Day after day: the date, its weekday, its week, its day and quarter. */
function calendar() {
	const tokens = DATES.parseFormat('YYYY-MM-DD dddd WW DDD Q', registry);
	const start = civil(1599, 12, 25);
	let expected = utc(start);
	let time = start;
	while (expected.getUTCFullYear() < 2402) {
		const year = expected.getUTCFullYear();
		const dayOfYear = (expected.getTime() - utc(civil(year, 1, 1)).getTime()) / DAY_MS + 1;
		const text = [
			`${year}-${pad(expected.getUTCMonth() + 1, 2)}-${pad(expected.getUTCDate(), 2)}`,
			WEEKDAYS[expected.getUTCDay()],
			pad(isoWeekOf(expected), 2),
			String(dayOfYear),
			String(Math.floor(expected.getUTCMonth() / 3) + 1)
		].join(' ');
		const actual = DATES.format(time, tokens, registry.locales.en);
		if (actual !== text) assert.strictEqual(actual, text, 'the calendar');
		time = shift(time, 1, 'd');
		expected = new Date(expected.getTime() + DAY_MS);
	}
}

/** Offsets in seconds, minutes, hours, days and weeks cross every boundary. */
function durations() {
	const seconds = { s: 1, min: 60, h: 3600, d: 86400, w: 604800 };
	for (const base of [
		civil(2024, 2, 28, 23, 59, 59),
		civil(2025, 12, 31, 0, 0, 0),
		civil(1969, 1, 1, 12, 34, 56),
		civil(2000, 3, 1, 1, 2, 3)
	])
		for (const [unit, length] of Object.entries(seconds))
			for (const amount of [1, -1, 59, -61, 25, 100000, -100000])
				assert.deepStrictEqual(
					shift(base, amount, unit),
					fromUtc(new Date(utc(base).getTime() + amount * length * 1000)),
					`${amount}${unit}`
				);
}

/** Months and years keep the time and clamp the day to the target month. */
function months() {
	const cases = [
		[civil(2025, 1, 31, 8, 9, 10), 1, 'm', [2025, 2, 28]],
		[civil(2024, 1, 31), 1, 'm', [2024, 2, 29]],
		[civil(1900, 1, 31), 1, 'm', [1900, 2, 28]],
		[civil(2000, 1, 31), 1, 'm', [2000, 2, 29]],
		[civil(2100, 1, 31), 1, 'm', [2100, 2, 28]],
		[civil(2025, 3, 31), -1, 'm', [2025, 2, 28]],
		[civil(2025, 12, 15), 1, 'm', [2026, 1, 15]],
		[civil(2025, 1, 15), -1, 'm', [2024, 12, 15]],
		[civil(2025, 1, 15), -13, 'm', [2023, 12, 15]],
		[civil(2025, 11, 30), 14, 'm', [2027, 1, 30]],
		[civil(2024, 2, 29), 1, 'y', [2025, 2, 28]],
		[civil(2024, 2, 29), 4, 'y', [2028, 2, 29]],
		[civil(2024, 2, 29), -1, 'y', [2023, 2, 28]]
	];
	// The end of every month, in a plain year.
	const ends = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
	ends.forEach((end, index) =>
		cases.push([civil(2025, 1, 31), index, 'm', [2025, index + 1, end]])
	);
	for (const [base, amount, unit, [year, month, day]] of cases)
		assert.deepStrictEqual(
			shift(base, amount, unit),
			{ ...base, year, month, day },
			`${amount}${unit} from ${base.year}-${base.month}-${base.day}`
		);
}

/** Offsets apply from left to right; a weekday offset always moves. */
function offsets() {
	const base = civil(2026, 1, 31, 1, 2, 3);
	assert.strictEqual(DATES.shift(base, undefined), base);
	assert.strictEqual(DATES.shift(base, []), base);
	assert.strictEqual(
		render(
			DATES.shift(base, [
				{ amount: 1, unit: 'm' },
				{ amount: 1, unit: 'd' }
			]),
			'YYYY-MM-DD'
		),
		'2026-03-01'
	);
	// 2026-02-01 is a Sunday.
	for (let from = 0; from < 7; from++) {
		const start = civil(2026, 2, 1 + from);
		for (let wanted = 0; wanted < 7; wanted++) {
			const ahead = (wanted - from + 7) % 7 || 7;
			const behind = (from - wanted + 7) % 7 || 7;
			assert.deepStrictEqual(
				DATES.shift(start, [{ amount: 1, weekday: wanted }]),
				shift(start, ahead, 'd'),
				`+weekday ${wanted} from ${from}`
			);
			assert.deepStrictEqual(
				DATES.shift(start, [{ amount: -1, weekday: wanted }]),
				shift(start, -behind, 'd'),
				`-weekday ${wanted} from ${from}`
			);
		}
	}
}

/** The split of a format into tokens and literals. */
function parsing() {
	const parse = (format) => DATES.parseFormat(format, registry);
	assert.deepStrictEqual(parse(''), []);
	assert.deepStrictEqual(parse('YYYY-MM'), [{ token: 'YYYY' }, { literal: '-' }, { token: 'MM' }]);
	assert.deepStrictEqual(parse('xyz'), [{ literal: 'xyz' }]);
	assert.deepStrictEqual(parse('[YYYY] x[D]D'), [{ literal: 'YYYY xD' }, { token: 'D' }]);
	assert.deepStrictEqual(parse('[a][b]'), [{ literal: 'ab' }]);
	assert.deepStrictEqual(parse('[]x'), [{ literal: 'x' }]);
	assert.deepStrictEqual(parse('[D'), [{ literal: '[' }, { token: 'D' }]);
	assert.deepStrictEqual(parse(']'), [{ literal: ']' }]);
	assert.deepStrictEqual(parse('DDDD'), [{ token: 'DDD' }, { token: 'D' }]);
	assert.deepStrictEqual(parse('ddddd'), [{ token: 'dddd' }, { literal: 'd' }]);
	assert.deepStrictEqual(parse('h A'), [{ token: 'h' }, { literal: ' ' }, { token: 'A' }]);
	assert.deepStrictEqual(parse('hha'), [{ token: 'hh' }, { token: 'a' }]);
	// Without an hour and a day half, or beside a 24-hour hour, they are letters.
	assert.deepStrictEqual(parse('h'), [{ literal: 'h' }]);
	assert.deepStrictEqual(parse('A'), [{ literal: 'A' }]);
	for (const format of ['H h A', 'HH hh a'])
		assert.deepStrictEqual(
			parse(format).map((entry) => entry.token || entry.literal),
			[format.split(' ')[0], ' ', format.split(' ')[1], ' ', format.split(' ')[2]],
			format
		);
	assert.strictEqual(render(civil(2026, 1, 1, 14), 'HH hh a'), '14 hh a');
	assert.strictEqual(render(civil(2026, 1, 1, 14), 'H h A'), '14 h A');
}

/** Every token, padded or not. */
function tokens() {
	const early = civil(2026, 3, 4, 9, 5, 7);
	for (const [token, expected] of [
		['YYYY', '2026'],
		['YY', '26'],
		['Q', '1'],
		['MM', '03'],
		['M', '3'],
		['MMMM', 'March'],
		['MMM', 'Mar'],
		['WW', '10'],
		['DDD', '63'],
		['DD', '04'],
		['D', '4'],
		['dddd', 'Wednesday'],
		['ddd', 'Wed'],
		['HH', '09'],
		['H', '9'],
		['mm', '05'],
		['ss', '07']
	])
		assert.strictEqual(render(early, token), expected, token);
	for (const [hour, expected] of [
		[0, '12 12 AM am'],
		[1, '1 01 AM am'],
		[11, '11 11 AM am'],
		[12, '12 12 PM pm'],
		[13, '1 01 PM pm'],
		[23, '11 11 PM pm']
	])
		assert.strictEqual(render(civil(2026, 1, 1, hour), 'h hh A a'), expected, `hour ${hour}`);
	assert.strictEqual(render(civil(2026, 1, 1, 15), 'h:mm a', 'ja'), '3:00 午後');
	assert.strictEqual(render(civil(999, 1, 2), 'YYYY YY'), '0999 99');
	assert.strictEqual(render(civil(5, 1, 2), 'YYYY YY'), '0005 05');
	assert.strictEqual(render(civil(2009, 1, 2), 'YY'), '09');
}

/** A month name takes the form beside a day number only when one stands there. */
function monthForms() {
	const time = civil(2026, 12, 1);
	assert.strictEqual(render(time, 'MMMM YYYY', 'ru'), 'декабрь 2026');
	assert.strictEqual(render(time, 'D MMMM', 'ru'), '1 декабря');
	assert.strictEqual(render(time, 'DD MMMM', 'ru'), '01 декабря');
	const may = civil(2026, 3, 1);
	assert.strictEqual(render(may, 'MMM', 'ru'), 'март');
	assert.strictEqual(render(may, 'D MMM', 'ru'), '1 мар.');
	assert.strictEqual(render(may, 'DD MMM', 'ru'), '01 мар.');
	assert.strictEqual(render(may, '[x]', 'ru'), 'x');
}

calendar();
durations();
months();
offsets();
parsing();
tokens();
monthForms();
console.log('template dates: calendar, offsets, month ends and tokens hold');
