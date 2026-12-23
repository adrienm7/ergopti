// _shared/ui/hotstring_template_dates.js

/**
 * ==============================================================================
 * MODULE: Hotstring Template Dates (JavaScript port)
 * DESCRIPTION:
 * The JavaScript twin of _shared/hotstrings/engine/template/datetime.lua: the
 * civil-time arithmetic, the offsets (`+7d`, `+mon`) and the format tokens of
 * the date and time variables. The shared corpus holds the three engines to one
 * result.
 *
 * FEATURES & RATIONALE:
 * 1. Offsets move the civil time, not an instant: `+1d` is the same wall clock
 *    time tomorrow, a month offset clamps the day to the target month.
 * 2. Names, styles and day halves come from the registry's `locales`.
 * 3. `h`, `hh`, `A` and `a` are the 12-hour clock only in a format with an hour,
 *    a day half and no `H`, so `HHhmm` still prints 14h05.
 * ==============================================================================
 */

'use strict';

// A classic script's top-level var is a global of the page (and of a vm context);
// the block keeps the rest of the file out of it.
// eslint-disable-next-line no-unused-vars
var HOTSTRING_TEMPLATE_DATES;
{
	const SECONDS_PER_DAY = 86400;
	const THURSDAY = 4;
	const DAYS_IN_MONTH = [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
	const UNIT_SECONDS = { s: 1, min: 60, h: 3600, d: SECONDS_PER_DAY, w: 7 * SECONDS_PER_DAY };
	const chars = (text) => Array.from(text);
	const mod = (a, b) => ((a % b) + b) % b;
	const floorDiv = (a, b) => Math.floor(a / b);
	const two = (value) => String(value).padStart(2, '0');

	// ====================================
	// ====================================
	// ======= 1/ Civil arithmetic ========
	// ====================================
	// ====================================

	const isLeap = (year) => year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
	const monthLength = (year, month) =>
		month === 2 && isLeap(year) ? 29 : DAYS_IN_MONTH[month - 1];

	function daysFromCivil(yearInput, month, day) {
		const year = month <= 2 ? yearInput - 1 : yearInput;
		const era = floorDiv(year, 400);
		const yearOfEra = year - era * 400;
		const shifted = month > 2 ? month - 3 : month + 9;
		const dayOfYear = floorDiv(153 * shifted + 2, 5) + day - 1;
		const dayOfEra =
			yearOfEra * 365 + floorDiv(yearOfEra, 4) - floorDiv(yearOfEra, 100) + dayOfYear;
		return era * 146097 + dayOfEra - 719468;
	}

	function civilFromDays(daysInput) {
		const days = daysInput + 719468;
		const era = floorDiv(days, 146097);
		const dayOfEra = days - era * 146097;
		const yearOfEra = floorDiv(
			dayOfEra - floorDiv(dayOfEra, 1460) + floorDiv(dayOfEra, 36524) - floorDiv(dayOfEra, 146096),
			365
		);
		const dayOfYear =
			dayOfEra - (365 * yearOfEra + floorDiv(yearOfEra, 4) - floorDiv(yearOfEra, 100));
		const shifted = floorDiv(5 * dayOfYear + 2, 153);
		const day = dayOfYear - floorDiv(153 * shifted + 2, 5) + 1;
		const month = shifted < 10 ? shifted + 3 : shifted - 9;
		const year = yearOfEra + era * 400 + (month <= 2 ? 1 : 0);
		return [year, month, day];
	}

	const weekdayOf = (days) => mod(days + THURSDAY, 7);

	function weeksInYear(year) {
		const p = (y) => mod(y + floorDiv(y, 4) - floorDiv(y, 100) + floorDiv(y, 400), 7);
		return p(year) === 4 || p(year - 1) === 3 ? 53 : 52;
	}

	function isoWeek(year, month, day) {
		const days = daysFromCivil(year, month, day);
		const isoWeekday = mod(weekdayOf(days) + 6, 7) + 1;
		const dayOfYear = days - daysFromCivil(year, 1, 1) + 1;
		const week = floorDiv(dayOfYear - isoWeekday + 10, 7);
		if (week < 1) return weeksInYear(year - 1);
		if (week > weeksInYear(year)) return 1;
		return week;
	}

	function addUnit(now, amount, unit) {
		if (unit === 'm' || unit === 'y') {
			const months = now.year * 12 + now.month - 1 + (unit === 'y' ? amount * 12 : amount);
			const year = floorDiv(months, 12);
			const month = mod(months, 12) + 1;
			return {
				year,
				month,
				day: Math.min(now.day, monthLength(year, month)),
				hour: now.hour,
				min: now.min,
				sec: now.sec
			};
		}
		const total =
			daysFromCivil(now.year, now.month, now.day) * SECONDS_PER_DAY +
			now.hour * 3600 +
			now.min * 60 +
			now.sec +
			amount * UNIT_SECONDS[unit];
		const days = floorDiv(total, SECONDS_PER_DAY);
		const rest = total - days * SECONDS_PER_DAY;
		const [year, month, day] = civilFromDays(days);
		return {
			year,
			month,
			day,
			hour: floorDiv(rest, 3600),
			min: floorDiv(mod(rest, 3600), 60),
			sec: mod(rest, 60)
		};
	}

	const weekdayIndex = (time) => weekdayOf(daysFromCivil(time.year, time.month, time.day));

	/** The days to the next (1) or previous (-1) wanted weekday, never zero. */
	function daysToWeekday(time, wanted, direction) {
		const distance = mod((wanted - weekdayIndex(time)) * direction, 7);
		return direction * (distance === 0 ? 7 : distance);
	}

	/**
	 * Applies offsets, `{ amount, unit }` or `{ amount: 1|-1, weekday }`, left to right.
	 * @param {object} now A civil time { year, month, day, hour, min, sec }.
	 * @param {object[]|undefined} offsets
	 * @returns {object} The shifted civil time.
	 */
	function shift(now, offsets) {
		let current = now;
		for (const offset of offsets || []) {
			current =
				offset.weekday === undefined
					? addUnit(current, offset.amount, offset.unit)
					: addUnit(current, daysToWeekday(current, offset.weekday, offset.amount), 'd');
		}
		return current;
	}

	// ====================================
	// ====================================
	// ======= 2/ Formats =================
	// ====================================
	// ====================================

	/** Whether the 12-hour tokens are tokens: an hour and a day half, no 24-hour hour. */
	function hasTwelveHourClock(tokens) {
		const names = tokens.map((entry) => entry.token);
		const holds = (...wanted) => wanted.some((name) => names.includes(name));
		return holds('h', 'hh') && holds('A', 'a') && !holds('H', 'HH');
	}

	/**
	 * Splits a format into tokens and literals; `[text]` is a literal.
	 * @param {string} format
	 * @param {object} registry The template registry; its `date_tokens` stand longest first.
	 * @returns {object[]} `{ token }` or `{ literal }` entries.
	 */
	function parseFormat(format, registry) {
		const tokenList = registry.date_tokens;
		const list = chars(format);
		const tokens = [];
		let index = 0;
		const addLiteral = (text) => {
			const last = tokens[tokens.length - 1];
			if (last && last.literal !== undefined) last.literal += text;
			else tokens.push({ literal: text });
		};
		while (index < list.length) {
			const character = list[index];
			let closing = -1;
			if (character === '[') {
				for (let scan = index + 1; scan < list.length; scan++) {
					if (list[scan] === ']') {
						closing = scan;
						break;
					}
				}
			}
			if (closing >= 0) {
				addLiteral(list.slice(index + 1, closing).join(''));
				index = closing + 1;
			} else {
				const rest = list.slice(index, index + 4).join('');
				const matched = tokenList.find((token) => rest.startsWith(token));
				if (matched) {
					tokens.push({ token: matched });
					index += matched.length;
				} else {
					addLiteral(character);
					index += 1;
				}
			}
		}
		if (!hasTwelveHourClock(tokens)) {
			tokens.forEach((entry, position) => {
				if (registry.twelve_hour_tokens.includes(entry.token))
					tokens[position] = { literal: entry.token };
			});
		}
		return tokens;
	}

	const twelveHour = (hour) => ((hour + 11) % 12) + 1;
	const dayOfYear = (time) =>
		daysFromCivil(time.year, time.month, time.day) - daysFromCivil(time.year, 1, 1) + 1;
	const dayHalf = (time, locale) => locale.meridiem[time.hour < 12 ? 0 : 1];

	/**
	 * Each token: (time, locale, besideDay) => text. `besideDay` says a day number
	 * stands in the format: Russian then writes « декабря », not « декабрь ».
	 */
	const TOKENS = {
		YYYY: (time) => String(time.year).padStart(4, '0'),
		YY: (time) => two(mod(time.year, 100)),
		Q: (time) => String(floorDiv(time.month - 1, 3) + 1),
		MM: (time) => two(time.month),
		M: (time) => String(time.month),
		MMMM: (time, locale, besideDay) =>
			((!besideDay && locale.months_alone) || locale.months)[time.month - 1],
		MMM: (time, locale, besideDay) =>
			((!besideDay && locale.months_short_alone) || locale.months_short)[time.month - 1],
		WW: (time) => two(isoWeek(time.year, time.month, time.day)),
		DDD: (time) => String(dayOfYear(time)),
		DD: (time) => two(time.day),
		D: (time) => String(time.day),
		dddd: (time, locale) => locale.weekdays[weekdayIndex(time)],
		ddd: (time, locale) => locale.weekdays_short[weekdayIndex(time)],
		HH: (time) => two(time.hour),
		H: (time) => String(time.hour),
		hh: (time) => two(twelveHour(time.hour)),
		h: (time) => String(twelveHour(time.hour)),
		mm: (time) => two(time.min),
		ss: (time) => two(time.sec),
		A: dayHalf,
		a: (time, locale) => dayHalf(time, locale).toLowerCase()
	};

	/**
	 * Formats a civil time.
	 * @param {object} time { year, month, day, hour, min, sec }
	 * @param {object[]} tokens From parseFormat.
	 * @param {object} locale The registry's `locales` record of a language.
	 * @returns {string}
	 */
	function format(time, tokens, locale) {
		const besideDay = tokens.some((entry) => entry.token === 'D' || entry.token === 'DD');
		return tokens
			.map((entry) =>
				entry.literal === undefined ? TOKENS[entry.token](time, locale, besideDay) : entry.literal
			)
			.join('');
	}

	HOTSTRING_TEMPLATE_DATES = Object.freeze({ shift, parseFormat, format });
}

// Node (tests) reads the module through a vm context or require().
if (typeof module !== 'undefined' && module.exports) module.exports = HOTSTRING_TEMPLATE_DATES;
