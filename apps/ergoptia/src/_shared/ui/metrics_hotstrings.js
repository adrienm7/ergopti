// _shared/ui/metrics_hotstrings.js

/**
 * ==============================================================================
 * MODULE: Metrics Hotstring Ranking
 * DESCRIPTION:
 * The pure rules behind the hotstring statistics of the typing dashboard, one
 * copy for the three systems: which hotstrings are used most or save the most
 * time, by family, and whether the habit of using them grows.
 *
 * FEATURES & RATIONALE:
 * 1. A saved character is worth the user's own time per character over the same
 *    range, as in the productivity card: no expansion is timed one by one.
 * 2. The habit is a rate, uses per thousand characters, not a count: a quiet
 *    week must not read as a lost habit. It is compared with the period of the
 *    same length just before, and not compared at all when that period holds
 *    too little typing to say anything.
 * 3. Rows with the same trigger and family are one hotstring, whatever device,
 *    day or application they come from.
 * 4. Pure: a classic script that defines one object, for the page and a vm. It
 *    stores nothing and draws nothing.
 * ==============================================================================
 */

const METRICS_HOTSTRING_ORDER = Object.freeze({ USES: 'uses', SAVED: 'saved_chars' });
// The habit is a rate per this many characters of finished text.
const METRICS_HOTSTRING_RATE_CHARS = 1000;
// Below this much text, one hotstring more or less swings the rate.
const METRICS_HOTSTRING_MIN_COMPARED_CHARS = 1000;

/**
 * Requires a count that is a finite number, zero or more.
 * @param {*} value - The count.
 * @param {string} name - What it counts, for the error.
 * @returns {number} The count.
 */
function metricsHotstringCount(value, name) {
	if (typeof value !== 'number' || !Number.isFinite(value) || value < 0)
		throw new TypeError(`metrics hotstrings: ${name} must be a count, got ${value}`);
	return value;
}

/** Orders two rows by one measure, then the other, then the name. */
function metricsHotstringComparator(order) {
	const other =
		order === METRICS_HOTSTRING_ORDER.USES
			? METRICS_HOTSTRING_ORDER.SAVED
			: METRICS_HOTSTRING_ORDER.USES;
	return (a, b) =>
		b[order] - a[order] || b[other] - a[other] || (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);
}

/**
 * Milliseconds the user takes per character over a range.
 * @param {number} chars - Characters typed by hand.
 * @param {number} timeMs - The time they took.
 * @returns {number} 0 when nothing was typed.
 */
function metricsMsPerChar(chars, timeMs) {
	return metricsHotstringCount(chars, 'chars') > 0
		? metricsHotstringCount(timeMs, 'time') / chars
		: 0;
}

/**
 * Sums usage rows by a key and ranks the sums.
 * @param {Array<object>} rows - { trigger, family, uses, saved_chars }.
 * @param {function(object): string} keyOf - The key of a row.
 * @param {function(object): object} labelOf - The fields that name a sum.
 * @param {string} order - One of METRICS_HOTSTRING_ORDER.
 * @param {number} perChar - Milliseconds per saved character.
 * @returns {Array<object>} Ranked sums with saved_ms and share (of uses).
 */
function rankMetricsUsage(rows, keyOf, labelOf, order, perChar) {
	if (order !== METRICS_HOTSTRING_ORDER.USES && order !== METRICS_HOTSTRING_ORDER.SAVED)
		throw new RangeError(`metrics hotstrings: unknown order ${order}`);
	const sums = new Map();
	let total = 0;
	for (const row of rows) {
		const uses = metricsHotstringCount(row.uses, 'uses');
		// An expansion shorter than its trigger costs characters, never saves some.
		const saved = Math.max(0, row.saved_chars);
		metricsHotstringCount(saved, 'saved_chars');
		if (uses === 0) continue;
		total += uses;
		const key = keyOf(row);
		const sum = sums.get(key) || { ...labelOf(row), uses: 0, saved_chars: 0 };
		sum.uses += uses;
		sum.saved_chars += saved;
		sums.set(key, sum);
	}
	return [...sums.values()].sort(metricsHotstringComparator(order)).map((sum) => ({
		...sum,
		saved_ms: sum.saved_chars * perChar,
		share: sum.uses / total
	}));
}

/**
 * The hotstrings used most, or that save the most time.
 * @param {Array<object>} rows - { trigger, family, uses, saved_chars }.
 * @param {object} options - { order, limit, msPerChar }.
 * @returns {Array<object>} { name, family, uses, saved_chars, saved_ms, share }.
 */
function rankMetricsHotstrings(rows, options) {
	const limit = metricsHotstringCount(options.limit, 'limit');
	return rankMetricsUsage(
		rows,
		(row) => JSON.stringify([row.family || '', row.trigger]),
		(row) => ({ name: row.trigger, family: row.family || '' }),
		options.order,
		metricsHotstringCount(options.msPerChar, 'msPerChar')
	).slice(0, limit);
}

/**
 * The same usage by hotstring family.
 * @param {Array<object>} rows - { trigger, family, uses, saved_chars }.
 * @param {object} options - { order, msPerChar }.
 * @returns {Array<object>} { name, uses, saved_chars, saved_ms, share }.
 */
function rankMetricsFamilies(rows, options) {
	return rankMetricsUsage(
		rows,
		(row) => row.family || '',
		(row) => ({ name: row.family || '' }),
		options.order,
		metricsHotstringCount(options.msPerChar, 'msPerChar')
	);
}

/** Sums the days whose ordinal lies in a closed interval. */
function metricsHabitWindow(days, first, last) {
	const sum = { uses: 0, chars: 0 };
	for (const day of days) {
		if (day.ordinal < first || day.ordinal > last) continue;
		sum.uses += metricsHotstringCount(day.uses, 'uses');
		sum.chars += metricsHotstringCount(day.chars, 'chars');
	}
	return {
		...sum,
		rate: sum.chars > 0 ? (sum.uses * METRICS_HOTSTRING_RATE_CHARS) / sum.chars : 0
	};
}

/**
 * Whether the habit of using hotstrings grows over a range.
 * @param {Array<object>} days - { ordinal, uses, chars }: the day number, the
 *   expansions and the characters of finished text of each day.
 * @param {number} first - The first day number of the range.
 * @param {number} last - Its last day number.
 * @returns {object} { current, previous, change }: each period as { uses,
 *   chars, rate }; previous and change (a fraction of the previous rate) are
 *   null when the previous period cannot be compared.
 */
function metricsHabitProgress(days, first, last) {
	if (!Number.isInteger(first) || !Number.isInteger(last) || last < first)
		throw new RangeError(`metrics hotstrings: range ${first} to ${last}`);
	const length = last - first + 1;
	const current = metricsHabitWindow(days, first, last);
	const previous = metricsHabitWindow(days, first - length, first - 1);
	const comparable =
		current.chars >= METRICS_HOTSTRING_MIN_COMPARED_CHARS &&
		previous.chars >= METRICS_HOTSTRING_MIN_COMPARED_CHARS &&
		previous.uses > 0;
	return {
		current,
		previous: comparable ? previous : null,
		change: comparable ? current.rate / previous.rate - 1 : null
	};
}

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var METRICS_HOTSTRINGS = Object.freeze({
	ORDER: METRICS_HOTSTRING_ORDER,
	RATE_CHARS: METRICS_HOTSTRING_RATE_CHARS,
	MIN_COMPARED_CHARS: METRICS_HOTSTRING_MIN_COMPARED_CHARS,
	msPerChar: metricsMsPerChar,
	rankHotstrings: rankMetricsHotstrings,
	rankFamilies: rankMetricsFamilies,
	habitProgress: metricsHabitProgress
});
