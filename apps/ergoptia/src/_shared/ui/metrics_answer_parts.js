// _shared/ui/metrics_answer_parts.js

/**
 * ==============================================================================
 * MODULE: Parts of the Metrics Answers
 * DESCRIPTION:
 * What the answers of both metrics windows are made of: a sentence with its
 * values, the trend of a series of days, and the line or the columns that draw
 * them (answer_charts.js). Needs metrics_numbers.js, metrics_calendar.js and the
 * page's own _t().
 * ==============================================================================
 */

const ANSWERS_TREND_DAYS = 6; // Fewer days than this have no trend to tell.
const ANSWERS_SMOOTH_DAYS = 7; // The drawn line averages a week, weekends included.

/** A day key written short, or its month alone. */
function answer_date(day, options = { day: 'numeric', month: 'short' }) {
	return locale_formatter(Intl.DateTimeFormat, { timeZone: 'UTC', ...options }).format(
		new Date(parseDateKey(day))
	);
}

/**
 * How the days of a series are named: with their year once it holds the same
 * day of two years.
 * @param {string[]} days - Day keys, oldest first.
 * @returns {function(string): string}
 */
function answer_day_names(days) {
	const year =
		days.length > 1 &&
		shiftMetricsDay(parseDateKey(days[0]), METRICS_CALENDAR_YEAR_DAYS) <=
			parseDateKey(days[days.length - 1]);
	return (day) =>
		answer_date(day, { day: 'numeric', month: 'short', ...(year && { year: 'numeric' }) });
}

/** A sentence with its values filled in. */
function answer_fill(sentence, values) {
	return Object.entries(values).reduce(
		(text, [name, value]) => text.split(`{${name}}`).join(value),
		sentence
	);
}

const answer_mean = (values) => values.reduce((sum, value) => sum + value, 0) / values.length;

/** The words every drawing needs: its table's head and the button that opens it. */
function answer_chart(label, head, points, format, more = {}) {
	return { label, head, points, format, valuesLabel: _t('common.chart_values'), ...more };
}

/** The first and last thirds of a series, when they tell a trend. */
function answer_trend(days) {
	if (days.length < ANSWERS_TREND_DAYS) return null;
	const third = Math.floor(days.length / 3);
	const values = days.map(({ value }) => value);
	const before = answer_mean(values.slice(0, third));
	const after = answer_mean(values.slice(-third));
	const steps = values.slice(1).map((value, i) => Math.abs(value - values[i]));
	return Math.abs(after - before) > answer_mean(steps) ? { before, after } : null;
}

/** The line of a measure over the selected days. */
function answer_line(days, label, unit, format) {
	const name = answer_day_names(days.map(({ day }) => day));
	const values = days.map(({ value }) => value);
	const low = Math.min(...values);
	const high = Math.max(...values);
	const room = Math.max((high - low) * 0.15, high * 0.01, 0.5);
	const step = 10 ** Math.max(0, Math.floor(Math.log10(high - low + room)));
	const bounds = [
		Math.max(0, Math.floor((low - room) / step) * step),
		Math.ceil((high + room) / step) * step
	];
	const chart = answer_chart(
		label,
		[_t('ui_typing.answer.day'), unit],
		days.map(({ day, value }) => ({ name: name(day), value })),
		format,
		{
			bounds,
			axis: (value) => number_text(value),
			smooth: values.map((_, i) =>
				answer_mean(values.slice(Math.max(0, i - ANSWERS_SMOOTH_DAYS + 1), i + 1))
			),
			marks: days
				.map(({ day }, index) => ({ day, index }))
				.filter(
					({ day, index }) => index === 0 || day.slice(0, 7) !== days[index - 1].day.slice(0, 7)
				)
				.map(({ day, index }) => ({ index, name: answer_date(day, { month: 'short' }) }))
		}
	);
	return (size) => AnswerCharts.line(chart, size);
}

/** Columns of named values. */
function answer_columns(points, label, head, format, more) {
	const chart = answer_chart(label, head, points, format, more);
	return (size) => AnswerCharts.columns(chart, size);
}

const answer_count = (value) => number_text(value);
