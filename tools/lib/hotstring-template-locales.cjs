// tools/lib/hotstring-template-locales.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Locale Data
 * DESCRIPTION:
 * Derives the `locales` section of the hotstring template registry from the
 * CLDR data of the pinned Node: for each driver language, the date and time
 * styles as template formats, the month and weekday names, the day halves of a
 * 12-hour clock and the number separators. The Lua, JavaScript and AutoHotkey
 * engines read that section, so `{date:long}` prints the same text everywhere.
 *
 * FEATURES & RATIONALE:
 * 1. Generated, never typed: the names and patterns come from Intl, and
 *    {tools.test}/test-hotstring-template-locales.cjs renders a whole year with
 *    them and compares it with Intl.
 * 2. Two month forms: `months` follows a day number (Russian « декабря ») and
 *    `months_alone` stands alone (« декабрь »); the second is written only when
 *    it differs.
 * 3. Plain characters: the no-break spaces and the direction marks CLDR puts in
 *    a few patterns become a space and disappear, because a typed date often
 *    lands in a form that refuses them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const repoPaths = require('./repo-paths.cjs');

const DATE_STYLES = ['short', 'medium', 'long', 'full'];
const TIME_STYLES = ['short', 'medium'];
const LATIN_DIGITS = 'latn';
const YEAR = 2026;
// 4 March 2026, 05:06:07: every field has one digit, so its width is visible.
const NARROW = new Date(YEAR, 2, 4, 5, 6, 7);
const AFTERNOON = new Date(YEAR, 2, 4, 17, 6, 7);
const DIRECTION_MARKS = /[\u200e\u200f\u061c]/g;
const NO_BREAK_SPACES = /[\u00a0\u202f\u2009]/g;
const DIGITS = /^\d+$/;

const plain = (text) => text.replace(DIRECTION_MARKS, '').replace(NO_BREAK_SPACES, ' ');
const formatter = (language, options) =>
	new Intl.DateTimeFormat(language, { numberingSystem: LATIN_DIGITS, ...options });
const partOf = (parts, type) => {
	const found = parts.find((part) => part.type === type);
	return found ? plain(found.value) : null;
};

/** The month names of one width after a day number, then alone. */
function monthNames(language, width) {
	const beside = formatter(language, { day: 'numeric', month: width, year: 'numeric' });
	const alone = formatter(language, { month: width });
	const months = [];
	const monthsAlone = [];
	for (let month = 0; month < 12; month++) {
		const date = new Date(YEAR, month, 1);
		const single = plain(alone.format(date));
		const besideDay = partOf(beside.formatToParts(date), 'month');
		// Japanese, Chinese and Korean write the number, then a literal.
		months.push(DIGITS.test(besideDay) ? single : besideDay);
		monthsAlone.push(single);
	}
	return { months, monthsAlone };
}

/** The weekday names of one width, Sunday first. */
function weekdayNames(language, width) {
	const names = formatter(language, { weekday: width });
	// 1 March 2026 is a Sunday.
	return Array.from({ length: 7 }, (_, day) => plain(names.format(new Date(YEAR, 2, 1 + day))));
}

/** A literal of a pattern: bracketed when a letter of it could read as a token. */
const literalOf = (text) => (/[A-Za-z]/.test(text) ? `[${text}]` : text);

/** The width of the month name a style writes, read in a month whose two names differ. */
function monthNameToken(styled, names) {
	const month = names.months.findIndex((name, index) => name !== names.monthsShort[index]);
	if (month < 0) return 'MMMM';
	const written = partOf(styled.formatToParts(new Date(YEAR, month, 1)), 'month');
	return written === names.months[month] ? 'MMMM' : 'MMM';
}

// How each part of a CLDR style reads as a format token: (value, style) => text.
const PART_TOKENS = {
	year: (value) => (value.length === 2 ? 'YY' : 'YYYY'),
	month: (value, style) => {
		if (!DIGITS.test(value)) return monthNameToken(style.format, style.names);
		return value.length === 2 ? 'MM' : 'M';
	},
	day: (value) => (value.length === 2 ? 'DD' : 'D'),
	weekday: (value, { names }) => (value === names.weekdays[NARROW.getDay()] ? 'dddd' : 'ddd'),
	hour: (value, { format }) => (format.resolvedOptions().hour12 ? 'h' : 'H').repeat(value.length),
	minute: () => 'mm',
	second: () => 'ss',
	dayPeriod: (value) => (value === value.toUpperCase() ? 'A' : 'a'),
	literal: (value) => literalOf(value)
};

/** One CLDR style as a template format. */
function patternOf(language, options, names) {
	const style = { format: formatter(language, options), names };
	return style.format
		.formatToParts(NARROW)
		.map((part) => {
			const token = PART_TOKENS[part.type];
			if (!token) throw new Error(`${language}: unexpected date part ${part.type}`);
			return token(plain(part.value), style);
		})
		.join('');
}

/** The names of the two halves of the day, as the language's own clock writes them. */
function dayHalves(language) {
	const own = formatter(language, { timeStyle: 'short' });
	const clock = own.resolvedOptions().hour12
		? own
		: formatter(language, { hour: 'numeric', hour12: true });
	return [NARROW, AFTERNOON].map((date) =>
		partOf(clock.formatToParts(date), 'dayPeriod').toUpperCase()
	);
}

/** The separators and grouping of the numbers of a language. */
function numberFormat(language) {
	const format = new Intl.NumberFormat(language, { numberingSystem: LATIN_DIGITS });
	const parts = format.formatToParts(1234567.5);
	const groups = parts.filter((part) => part.type === 'integer').map((part) => part.value.length);
	const small = format.formatToParts(1234).some((part) => part.type === 'group');
	return {
		decimal: parts.find((part) => part.type === 'decimal').value,
		group: parts.find((part) => part.type === 'group').value,
		// Digits before the first separator a four-digit number needs (Spanish: 1234 but 12.345).
		min_leading: small ? 1 : 2,
		// Indian numbering groups by two after the first three.
		secondary: groups[groups.length - 2]
	};
}

/** The locale record of one language. */
function localeOf(language) {
	const long = monthNames(language, 'long');
	const short = monthNames(language, 'short');
	const names = {
		months: long.months,
		monthsShort: short.months,
		weekdays: weekdayNames(language, 'long')
	};
	const same = (left, right) => left.every((value, index) => value === right[index]);
	return {
		date: Object.fromEntries(
			DATE_STYLES.map((style) => [style, patternOf(language, { dateStyle: style }, names)])
		),
		time: Object.fromEntries(
			TIME_STYLES.map((style) => [style, patternOf(language, { timeStyle: style }, names)])
		),
		months: long.months,
		months_short: short.months,
		...(same(long.months, long.monthsAlone) ? {} : { months_alone: long.monthsAlone }),
		...(same(short.months, short.monthsAlone) ? {} : { months_short_alone: short.monthsAlone }),
		weekdays: names.weekdays,
		weekdays_short: weekdayNames(language, 'short'),
		meridiem: dayHalves(language),
		number: numberFormat(language)
	};
}

/**
 * The `locales` section of the registry.
 * @param {string[]} languages The driver language codes.
 * @returns {Record<string, object>} One record per language, in the given order.
 */
function templateLocales(languages) {
	return Object.fromEntries(languages.map((language) => [language, localeOf(language)]));
}

/**
 * The languages the drivers ship, read from the i18n package.
 * @returns {string[]} Codes such as `fr`, sorted.
 */
function driverLanguages() {
	return fs
		.readdirSync(repoPaths.abs('i18n.package', 'locales'))
		.filter((name) => name.endsWith('.json'))
		.map((name) => name.slice(0, -'.json'.length))
		.sort();
}

module.exports = {
	templateLocales,
	driverLanguages,
	plain,
	DATE_STYLES,
	TIME_STYLES,
	LATIN_DIGITS
};
