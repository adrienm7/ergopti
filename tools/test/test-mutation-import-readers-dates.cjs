// tools/test/test-mutation-import-readers-dates.cjs

/**
 * ==============================================================================
 * MODULE: Import Date Formats Test
 * DESCRIPTION:
 * Translates the date patterns of the source tools (strftime, ICU, Moment) and
 * types the answer with the in-app date engine at a fixed time: the text read
 * here is what the imported hotstring types.
 *
 * ROOT CAUSE ENCODED:
 * A padding modifier (%-d) was dropped by halves, so its letter was typed as
 * text, and an apostrophe inside ICU quoted text was lost.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadReaders, plain } = require('./support/mutation-import-readers.cjs');

const loaded = loadReaders();
const { Import, dates, registry } = loaded;
// Thursday 5 March 2026, 14:07:09.
const NOW = { year: 2026, month: 3, day: 5, hour: 14, min: 7, sec: 9 };
const type = (format) =>
	dates.format(NOW, dates.parseFormat(format, registry), registry.locales.en);

/** Checks what a source pattern types here, and what the preview is told. */
function types(dialect, pattern, text, ...told) {
	const { format, lookalikes } = plain(Import.translateDate(pattern, dialect));
	assert.deepEqual(
		[type(format), lookalikes],
		[text, told],
		`${dialect} ${pattern} became ${format}`
	);
}
const APPROXIMATED = 'date_token_approximated';
const DROPPED = 'date_token_dropped';

// ====================================
// ======= 1/ strftime ================
// ====================================

for (const [pattern, text] of [
	['%Y', '2026'],
	['%y', '26'],
	['%m', '03'],
	['%d', '05'],
	['%H', '14'],
	['%M', '07'],
	['%S', '09'],
	['%A', 'Thursday'],
	['%a', 'Thu'],
	['%B', 'March'],
	['%b', 'Mar'],
	['%h', 'Mar'],
	['%F', '2026-03-05'],
	['%T', '14:07:09'],
	['%R', '14:07'],
	['%D', '03/05/26'],
	['%%', '%'],
	['%-d/%-m %-H', '5/3 14'],
	['%0d/%0m', '05/03']
])
	types('strftime', pattern, text);
types('strftime', '%0e', '05', APPROXIMATED);
types('strftime', '%e', '05', APPROXIMATED);
types('strftime', '%I', '14', APPROXIMATED);
types('strftime', '%_d %-M %^a', '05 07 Thu', APPROXIMATED);
for (const unknown of ['%q', '%p', '%z', '%:z', '%::z', '%.3f', '%3f', '%-j'])
	types('strftime', `a${unknown}b`, 'ab', DROPPED);
types('strftime', '%', '', DROPPED);
types('strftime', 'a%', 'a', DROPPED);
types('strftime', 'Le %d à %Hh%M', 'Le 05 à 14h07');
types('strftime', "%d o'clock [x]", "05 o'clock x");

// ====================================
// ======= 2/ ICU =====================
// ====================================

for (const [pattern, text] of [
	['yyyy', '2026'],
	['yy', '26'],
	['y', '2026'],
	['MMMM', 'March'],
	['MMM', 'Mar'],
	['MM', '03'],
	['dd', '05'],
	['EEEE', 'Thursday'],
	['EEE', 'Thu'],
	['dddd', 'Thursday'],
	['ddd', 'Thu'],
	['HH', '14'],
	['mm', '07'],
	['ss', '09'],
	['yyyy-MM-dd', '2026-03-05'],
	['yyyyMMdd', '20260305']
])
	types('icu', pattern, text);
for (const [pattern, text] of [
	['M', '03'],
	['d', '05'],
	['H', '14'],
	['hh', '14'],
	['h', '14'],
	['m', '07'],
	['s', '09']
])
	types('icu', pattern, text, APPROXIMATED);
types('icu', 'd/M d/M', '05/03 05/03', APPROXIMATED);
types('icu', 'HH a z', '14  ', DROPPED);
types('icu', "'Week of' d MMMM", 'Week of 05 March', APPROXIMATED);
types('icu', "HH 'o''clock'", "14 o'clock");
types('icu', "HH''mm", "14'07");
types('icu', "''yy", "'26");
types('icu', "yy''", "26'");
types('icu', "HH 'h", '14 h');
types('icu', "yy 'and", '26 and');
types('icu', "HH'", '14');

// ====================================
// ======= 3/ Moment ==================
// ====================================

for (const [pattern, text] of [
	['YYYY', '2026'],
	['YY', '26'],
	['MMMM', 'March'],
	['MMM', 'Mar'],
	['MM', '03'],
	['DD', '05'],
	['dddd', 'Thursday'],
	['ddd', 'Thu'],
	['HH', '14'],
	['mm', '07'],
	['ss', '09'],
	['[Today] dddd', 'Today Thursday'],
	['[Due', 'Due'],
	['HH[h]mm', '14h07']
])
	types('moment', pattern, text);
for (const [pattern, text] of [
	['M', '03'],
	['Do', '05'],
	['D', '05'],
	['H', '14'],
	['hh', '14'],
	['h', '14'],
	['m', '07'],
	['s', '09']
])
	types('moment', pattern, text, APPROXIMATED);
types('moment', 'A', '', DROPPED);
types('moment', 'YY] x', '26 ', DROPPED);
types('moment', "'YY'", "'26'");

// ====================================
// ======= 4/ Refusals ================
// ====================================

assert.deepEqual(plain(Import.translateDate('', 'icu')), { format: '', lookalikes: [] });
assert.throws(() => Import.translateDate('%Y', 'posix'), {
	message: 'hotstring import: unknown date dialect posix'
});
assert.equal(
	Import.translateDate('dd. ', 'icu').format,
	'DD. ',
	'punctuation needs no literal brackets'
);

// The longest source token is read first, however long its in-app twin is.
loaded.parts.DATE_DIALECTS.probe = [
	['a', 'twice-written'],
	['aa', 'b']
];
assert.equal(Import.translateDate('aa', 'probe').format, 'b');

console.log('ok - import date formats');
