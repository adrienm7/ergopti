// tools/test/test-lib-hotstring-template-locales.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Locale Shapes Test
 * DESCRIPTION:
 * Pins the formats of the languages whose dates and numbers differ in kind: the
 * order of the parts, the words between them, the month forms, the halves of a
 * day and the grouping of digits.
 *
 * ROOT CAUSE ENCODED:
 * The registry is generated from this module, so comparing the two agrees on any
 * mistake they share. These values are the ones the CLDR publishes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	plain,
	templateLocales,
	driverLanguages
} = require('../lib/hotstrings/hotstring-template-locales.cjs');

assert.equal(plain('\u200e5\u00a0h\u202f06\u2009x\u200f\u061c'), '5 h 06 x');
const languages = ['ja', 'en', 'es', 'fr', 'hi', 'ko', 'pl', 'ru'];
const locales = templateLocales(languages);
assert.deepEqual(Object.keys(locales), languages, 'the languages keep the order asked');

for (const [language, short, medium, long, full, time] of [
	['en', 'M/D/YY', 'MMM D, YYYY', 'MMMM D, YYYY', 'dddd, MMMM D, YYYY', 'h:mm A'],
	['es', 'D/M/YY', 'D MMM YYYY', 'D[ de ]MMMM[ de ]YYYY', 'dddd, D[ de ]MMMM[ de ]YYYY', 'H:mm'],
	['fr', 'DD/MM/YYYY', 'D MMM YYYY', 'D MMMM YYYY', 'dddd D MMMM YYYY', 'HH:mm'],
	['hi', 'D/M/YY', 'D MMM YYYY', 'D MMMM YYYY', 'dddd, D MMMM YYYY', 'h:mm a'],
	['ja', 'YYYY/MM/DD', 'YYYY/MM/DD', 'YYYY年M月D日', 'YYYY年M月D日dddd', 'H:mm'],
	['ko', 'YY. M. D.', 'YYYY. M. D.', 'YYYY년 MMMM D일', 'YYYY년 MMMM D일 dddd', 'A h:mm'],
	['ru', 'DD.MM.YYYY', 'D MMM YYYY г.', 'D MMMM YYYY г.', 'dddd, D MMMM YYYY г.', 'HH:mm']
]) {
	assert.deepEqual(locales[language].date, { short, medium, long, full }, language);
	assert.deepEqual(
		locales[language].time,
		{ short: time, medium: time.replace('mm', 'mm:ss') },
		language
	);
}

const { en, es, fr, hi, ja, ko, pl, ru } = locales;
assert.deepEqual(
	[en.months.length, en.months[0], en.months[11], en.months_short[8]],
	[12, 'January', 'December', 'Sep']
);
assert.deepEqual(
	[en.weekdays[0], en.weekdays[6], en.weekdays_short[3]],
	['Sunday', 'Saturday', 'Wed']
);
assert.deepEqual([fr.weekdays.length, fr.weekdays_short[0]], [7, 'dim.']);
// The form alone is written only for a language that has another one.
assert.deepEqual([ru.months[11], ru.months_alone[11]], ['декабря', 'декабрь']);
assert.deepEqual([ru.months_short[2], ru.months_short_alone[2]], ['мар.', 'март']);
assert.deepEqual([pl.months[0], pl.months_alone[0]], ['stycznia', 'styczeń']);
assert.ok(!('months_short_alone' in pl), 'Polish has one short form');
assert.ok(!('months_alone' in fr) && !('months_short_alone' in fr));
// A month written as a number and a word is that whole text.
assert.deepEqual([ja.months[0], ja.months_short[11], ko.months[2]], ['1月', '12月', '3월']);
assert.ok(!('months_alone' in ja));

assert.deepEqual(
	[en.meridiem, ja.meridiem],
	[
		['AM', 'PM'],
		['午前', '午後']
	]
);
assert.deepEqual(hi.meridiem, ['AM', 'PM'], 'the halves are written in capitals');
assert.deepEqual(es.meridiem, ['A. M.', 'P. M.'], 'a language on 24 hours has halves too');

assert.deepEqual(en.number, { decimal: '.', group: ',', min_leading: 1, secondary: 3 });
assert.deepEqual(es.number, { decimal: ',', group: '.', min_leading: 2, secondary: 3 });
assert.deepEqual(hi.number, { decimal: '.', group: ',', min_leading: 1, secondary: 2 });

const { formatToParts } = Intl.DateTimeFormat.prototype;
Intl.DateTimeFormat.prototype.formatToParts = function (date) {
	return formatToParts
		.call(this, date)
		.map((part) => ({ ...part, type: part.type === 'day' ? 'era' : part.type }));
};
try {
	assert.throws(() => templateLocales(['fr']), /^Error: fr: unexpected date part era$/);
} finally {
	Intl.DateTimeFormat.prototype.formatToParts = formatToParts;
}

// No style of these languages writes the short weekday today; one may tomorrow.
Intl.DateTimeFormat.prototype.formatToParts = function (date) {
	return formatToParts
		.call(this, date)
		.map((part) => (part.type === 'weekday' ? { ...part, value: 'Wed' } : part));
};
try {
	assert.equal(templateLocales(['en']).en.date.full, 'ddd, MMMM D, YYYY');
} finally {
	Intl.DateTimeFormat.prototype.formatToParts = formatToParts;
}

const read = fs.readdirSync;
fs.readdirSync = (folder) => {
	assert.ok(read(folder).includes('en.json'), 'the locales are those of the i18n package');
	return ['zz.json', 'aa.json', 'README.md', 'mm.json.bak'];
};
try {
	assert.deepEqual(driverLanguages(), ['aa', 'zz']);
} finally {
	fs.readdirSync = read;
}
console.log('[OK] hotstring template locale shapes: the formats of eight languages as published.');
