// tools/test/test-mutation-shared-data-pac-time.cjs

/**
 * ==============================================================================
 * MODULE: PAC Calendar Helpers
 * DESCRIPTION:
 * weekdayRange, timeRange and dateRange of a proxy script: inclusive limits,
 * ranges that wrap, GMT against local time and refused arguments.
 *
 * FEATURES & RATIONALE:
 * 1. The clock is set per case; the fixture's zone is 5 h 45 min east of UTC.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

const { loadPac } = require('./lib/mutation-shared-data-pac.cjs');

const { pac, at } = loadPac();

/** Asserts one function over rows of arguments that must all answer `expected`. */
function all(name, expected, rows) {
	for (const args of rows) {
		assert.equal(pac[name](...args), expected, `${name}(${JSON.stringify(args)})`);
	}
}
const yes = (name, ...rows) => all(name, true, rows);
const no = (name, ...rows) => all(name, false, rows);

// ===============================
// ===== 1) Weekdays =============
// ===============================

// Friday 2026-01-02 in GMT, already Saturday locally.
at('2026-01-02T23:30:15Z');
yes('weekdayRange', ['FRI', 'GMT'], ['SAT'], ['MON', 'SAT'], ['SAT', 'SAT'], ['FRI', 'MON']);
yes('weekdayRange', ['THU', 'FRI', 'GMT'], ['FRI', 'SUN', 'GMT'], ['SAT', 'FRI']);
no('weekdayRange', ['SAT', 'GMT'], ['FRI'], ['SUN', 'FRI'], ['SUN', 'THU', 'GMT']);
no('weekdayRange', [], ['GMT'], ['SAT', 'SAT', 'SAT'], ['XXX'], ['SAT', 'XXX'], ['XXX', 'SAT']);
no('weekdayRange', ['SAT', 'gmt'], [6]);
at('2026-01-04T00:00:00Z');
yes('weekdayRange', ['SUN'], ['SAT', 'SUN'], ['SUN', 'MON'], ['SAT', 'MON']);
no('weekdayRange', ['MON', 'SAT']);

// Every day and month name is known; 2026-02-01 is a Sunday.
for (const [index, day] of ['SUN', 'MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT'].entries()) {
	at(`2026-02-0${index + 1}T12:00:00Z`);
	yes('weekdayRange', [day]);
}
const MONTHS = 'JAN FEB MAR APR MAY JUN JUL AUG SEP OCT NOV DEC'.split(' ');
for (const [index, month] of MONTHS.entries()) {
	at(`2026-${String(index + 1).padStart(2, '0')}-15T12:00:00Z`);
	yes('dateRange', [month]);
}

// ===============================
// ===== 2) Hours ================
// ===============================

// 10:30:15 GMT, 16:15:15 locally.
at('2026-03-10T10:30:15Z');
yes('timeRange', [16], [10, 'GMT'], [10, 10, 'GMT'], [9, 10, 'GMT'], [10, 11, 'GMT']);
yes('timeRange', [23, 10, 'GMT'], [10, 0, 'GMT'], [0, 23]);
no('timeRange', [10], [11, 9, 'GMT'], [11, 23, 'GMT'], [0, 9, 'GMT']);
no('timeRange', [], ['GMT'], [1, 2, 3], [1, 2, 3, 4, 5], [1, 2, 3, 4, 5, 6, 7]);
no(
	'timeRange',
	[24],
	[24, 23],
	[-1, 23],
	[0, 24],
	[0, 23.5],
	['0', 23],
	[0, '23'],
	[NaN, 23],
	[0, Infinity]
);

// Hour and minute pairs: the end minute is covered to its last second.
yes('timeRange', [10, 30, 10, 30, 'GMT'], [16, 15, 16, 15], [0, 0, 23, 59]);
yes('timeRange', [9, 0, 10, 30, 'GMT'], [23, 0, 11, 0, 'GMT'], [10, 30, 0, 0, 'GMT']);
no('timeRange', [10, 31, 11, 0, 'GMT'], [9, 0, 10, 29, 'GMT'], [23, 0, 10, 29, 'GMT']);
no('timeRange', [24, 0, 23, 0], [0, 0, 24, 0], [0, 60, 23, 0], [0, 0, 23, 60], [0, -1, 23, 0]);
at('2026-03-10T10:30:00Z');
yes('timeRange', [10, 0, 10, 30, 'GMT'], [10, 30, 11, 0, 'GMT']);
at('2026-03-10T10:30:59Z');
yes('timeRange', [10, 0, 10, 30, 'GMT']);

// With seconds, both ends exact.
at('2026-03-10T10:30:30Z');
yes('timeRange', [10, 30, 30, 10, 30, 30, 'GMT'], [10, 0, 0, 10, 30, 30, 'GMT']);
yes(
	'timeRange',
	[10, 30, 30, 11, 0, 0, 'GMT'],
	[0, 0, 0, 23, 59, 59],
	[23, 0, 0, 10, 31, 0, 'GMT']
);
no('timeRange', [10, 30, 31, 11, 0, 0, 'GMT'], [10, 0, 0, 10, 30, 29, 'GMT']);
no('timeRange', [0, 0, 60, 23, 59, 59], [0, 0, 0, 23, 59, 60], [0, 60, 0, 23, 59, 59]);
no('timeRange', [24, 0, 0, 23, 59, 59], [0, 0, 0, 24, 59, 59], [0, 0, 0, 23, 60, 59]);
// Each unit weighs its own number of seconds.
at('2026-03-10T02:00:00Z');
yes('timeRange', [1, 59, 59, 2, 0, 0, 'GMT'], [1, 59, 2, 0, 'GMT']);
no('timeRange', [2, 0, 1, 2, 1, 0, 'GMT'], [2, 1, 3, 0, 'GMT'], [0, 0, 1, 59, 'GMT']);
at('2026-03-10T00:01:00Z');
yes('timeRange', [0, 0, 59, 0, 1, 0, 'GMT']);
no('timeRange', [0, 0, 0, 0, 0, 59, 'GMT']);

// ===============================
// ===== 3) Short date forms =====
// ===============================

// 2026-03-10 GMT, the 11th locally.
at('2026-03-10T20:00:00Z');
yes('dateRange', [11], [10, 'GMT'], [10, 11], [11, 12], [28, 11], [11, 3], ['MAR']);
no('dateRange', [10], [12, 31], [1, 10], [12, 10]);
yes('dateRange', ['JAN', 'MAR'], ['MAR', 'DEC'], ['NOV', 'MAR'], ['MAR', 'FEB']);
no('dateRange', ['APR', 'DEC'], ['JAN', 'FEB'], ['APR', 'FEB'], ['mar']);
no('dateRange', ['XXX', 'MAR'], ['MAR', 'XXX'], ['MAR', 11], [11, 'MAR']);
yes('dateRange', [2026], [2025, 2026], [2026, 2027], [32, 2147483647]);
no('dateRange', [32, 11], [2027], [2024, 2025], [2027, 2028], [31, 2030], [0, 11], [11, 32]);
no('dateRange', [2000, 2147483648], [2000.5, 2030], [2000, '2030'], [], ['GMT'], [1, 2, 3]);
no('dateRange', [1, 'JAN', 2, 'FEB', 3], [1, 'JAN', 2026, 2, 'FEB', 2026, 1]);
at('2026-03-31T00:00:00Z');
yes('dateRange', [31, 'GMT'], [31, 31], [1, 31]);

// ===============================
// ===== 4) Two-endpoint forms ===
// ===============================

at('2026-03-10T12:00:00Z');
// Day and month.
yes('dateRange', [10, 'MAR', 10, 'MAR'], [1, 'MAR', 20, 'MAR'], [1, 'JAN', 31, 'DEC']);
yes('dateRange', [1, 'DEC', 10, 'MAR'], [10, 'MAR', 1, 'JAN'], [28, 'FEB', 10, 'MAR']);
no('dateRange', [11, 'MAR', 20, 'MAR'], [1, 'MAR', 9, 'MAR'], [1, 'DEC', 9, 'MAR']);
no('dateRange', [0, 'MAR', 20, 'MAR'], [32, 'JAN', 20, 'MAR'], [1.5, 'MAR', 20, 'MAR']);
no('dateRange', [1, 'XXX', 20, 'MAR'], [1, 'JAN', 20, 'XXX'], [31, 'APR', 1, 'MAR']);
no('dateRange', [29, 'FEB', 20, 'MAR'], [1, 'JAN', 31, 'SEP']);
// Month and year.
yes('dateRange', ['MAR', 2026, 'MAR', 2026], ['DEC', 2025, 'APR', 2026], ['MAR', 32, 'APR', 2030]);
no('dateRange', ['APR', 2026, 'DEC', 2026], ['JAN', 2025, 'FEB', 2026], ['MAR', 2027, 'MAR', 2025]);
no('dateRange', ['XXX', 2025, 'APR', 2026], ['JAN', 2025, 'XXX', 2027], ['JAN', 31, 'APR', 2030]);
no('dateRange', ['JAN', 2025.5, 'APR', 2030], ['JAN', '2025', 'APR', 2030]);
no('dateRange', ['JAN', 2025, 'APR', 2147483648]);
yes('dateRange', ['JAN', 2025, 'APR', 2147483647]);
// Day, month and year: never wraps.
yes('dateRange', [10, 'MAR', 2026, 10, 'MAR', 2026], [31, 'DEC', 2025, 1, 'APR', 2026]);
yes('dateRange', [1, 'JAN', 32, 31, 'DEC', 9999], [29, 'FEB', 2024, 10, 'MAR', 2026]);
no('dateRange', [11, 'MAR', 2026, 1, 'APR', 2026], [1, 'JAN', 2026, 9, 'MAR', 2026]);
no('dateRange', [1, 'APR', 2026, 1, 'FEB', 2026], [29, 'FEB', 2025, 1, 'APR', 2026]);
no('dateRange', [1, 'JAN', 31, 1, 'APR', 2030], [1, 'JAN', '2025', 1, 'APR', 2030]);
no('dateRange', [1, 'JAN', 2025, 1, 'APR', 300000], [1, 'XXX', 2025, 1, 'APR', 2030]);
no('dateRange', [0, 'MAR', 2025, 1, 'APR', 2030], [1, 'JAN', 2025, 32, 'JAN', 2030]);

// A day, a month and a year each outweigh the smaller units.
at('2026-01-31T12:00:00Z');
no('dateRange', [1, 'FEB', 5, 'FEB'], [1, 'FEB', 2026, 5, 'FEB', 2026]);
at('2026-02-01T12:00:00Z');
no('dateRange', [30, 'JAN', 31, 'JAN'], [30, 'JAN', 2026, 31, 'JAN', 2026]);
at('2025-12-31T12:00:00Z');
no('dateRange', [1, 'JAN', 2026, 5, 'JAN', 2026], ['JAN', 2026, 'FEB', 2026]);
yes('dateRange', [31, 'DEC', 2025, 1, 'JAN', 2026], ['DEC', 2025, 'JAN', 2026]);
at('2026-01-01T12:00:00Z');
yes('dateRange', [31, 'DEC', 2025, 1, 'JAN', 2026]);
no('dateRange', [31, 'DEC', 2025, 31, 'DEC', 2025], ['DEC', 2025, 'DEC', 2025]);

// A count of arguments no form has is refused.
at('2026-05-10T12:00:00Z');
no('dateRange', [1, 'JAN', 0, 0, 31, 'DEC', 0, 0]);
// A range with years written backwards is empty, it does not wrap.
no('dateRange', [1, 'APR', 2026, 1, 'FEB', 2026], ['APR', 2026, 'FEB', 2026]);

// The year, month and day follow GMT when asked to.
at('2025-12-31T20:00:00Z');
yes('dateRange', [2026], [2025, 'GMT'], ['JAN'], ['DEC', 'GMT'], [1], [31, 'GMT']);

console.log('PASS PAC calendar helpers');
