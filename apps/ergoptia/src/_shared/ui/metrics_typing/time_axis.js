// _shared/ui/metrics_typing/time_axis.js

/**
 * ==============================================================================
 * MODULE: Time Axes of the Typing Charts
 * DESCRIPTION:
 * 1. The date adapter Chart.js asks for on a time axis, for the only two this page
 * draws: the hours of a day and the five-minute steps of an hour, in local time
 * and in the interface language. A general date library did this for 50 KB.
 *
 * 2. The dates of the daily charts, which place civil days on a linear axis and
 *    write each on two lines.
 * ==============================================================================
 */

const TIME_AXIS_UNITS = {
	millisecond: 1,
	second: 1000,
	minute: 60000,
	hour: 3600000,
	day: 86400000
};

/** The local start of the unit a moment falls in. */
function time_axis_start(time, unit) {
	const date = new Date(time);
	if (unit === 'day') return date.setHours(0, 0, 0, 0);
	if (unit === 'hour') return date.setMinutes(0, 0, 0);
	if (unit === 'minute') return date.setSeconds(0, 0);
	if (unit === 'second') return date.setMilliseconds(0);
	throw new Error(`time_axis.js: no start of ${unit}`);
}

const TIME_AXIS = {
	formats: () => ({ minute: 'minute', hour: 'hour' }),
	parse: (value) => (value === null || value === undefined ? null : Number(value)),
	format: (time, unit) =>
		new Intl.DateTimeFormat(
			number_locale(),
			unit === 'minute' ? { hour: 'numeric', minute: '2-digit' } : { hour: 'numeric' }
		).format(time),
	// A day is a calendar step: it keeps its hour across a clock change.
	add: (time, amount, unit) =>
		unit === 'day'
			? new Date(time).setDate(new Date(time).getDate() + amount)
			: time + amount * TIME_AXIS_UNITS[unit],
	diff: (later, earlier, unit) => (later - earlier) / TIME_AXIS_UNITS[unit],
	startOf: (time, unit) => time_axis_start(time, unit),
	endOf: (time, unit) => TIME_AXIS.add(time_axis_start(time, unit), 1, unit) - 1
};

// Day/month name arrays resolved at call time so i18n strings injected
// after script parse are always reflected in axis labels.
function days_fr() {
	return [0, 1, 2, 3, 4, 5, 6].map((i) => _t('ui_typing.day_' + i));
}
function months_fr() {
	return [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11].map((i) => _t('ui_typing.month_' + i));
}

/**
 * Returns a two-line French day tick label for a canonical daily x-axis value.
 * Used with ticks.color: "transparent" so Chart.js reserves the correct two-line
 * height while the DAY_TICK_RENDERER plugin redraws the text with bold dates.
 * @param {number} value - Timestamp in milliseconds.
 * @returns {string[]} [dayName, "d month"] — e.g. ["lundi", "12 avr."]
 */
function _format_day_tick(value) {
	const d = new Date(value);
	return [days_fr()[d.getUTCDay()], `${d.getUTCDate()} ${months_fr()[d.getUTCMonth()]}`];
}

// How many dates a daily axis writes, whatever the length of the period.
const DAY_TICKS = 6;

/**
 * The ticks of a daily axis: a whole number of days apart, so that each names a
 * day of the data, and level, so that no height is kept for slanted words.
 * @param {number} [most] - The most dates the axis has room for.
 * @returns {object} The scale's ticks options, drawn by DAY_TICK_RENDERER.
 */
function day_ticks(most = DAY_TICKS) {
	const days = Object.keys(app_state.time_series).sort();
	const span = days.length
		? (parseDateKey(days[days.length - 1]) - parseDateKey(days[0])) / METRICS_DAY_MILLISECONDS
		: 0;
	return {
		stepSize: Math.max(1, Math.ceil(span / most)) * METRICS_DAY_MILLISECONDS,
		maxRotation: 0,
		color: 'transparent',
		callback: _format_day_tick
	};
}

// Canvas IDs of daily charts that use the two-line day+date tick renderer.
// Identified by canvas ID to avoid adding unknown properties to Chart.js options objects,
// which can interfere with Chart.js 4's internal option resolution pipeline.
const DAY_TICK_CANVAS_IDS = new Set([
	'delegation_chart',
	'wpm_chart',
	'precision_chart',
	'hs_sparkline',
	'llm_sparkline'
]);

// Daily axes use linear UTC day ordinals; local time axes retain their own hour labels.
// Plugin: redraws daily x-axis tick labels as two lines — day name (normal) + date (bold).
// Charts in DAY_TICK_CANVAS_IDS must also set ticks.color: "transparent" so Chart.js
// reserves two-line height without drawing its own unstyled labels.
const DAY_TICK_RENDERER = {
	id: 'day_tick_renderer',
	afterDraw(chart) {
		const xScale = chart.scales.x;
		if (!xScale || xScale.type !== 'linear' || !DAY_TICK_CANVAS_IDS.has(chart.canvas?.id)) return;

		const ctx = chart.ctx;
		const ticks = xScale.ticks;
		if (!ticks?.length) return;

		const tick_opts = xScale.options.ticks || {};
		const font_cfg = tick_opts.font || {};
		// Read font size from the scale config (sparklines use 10, main charts default to 12)
		const size = (typeof font_cfg === 'object' ? font_cfg.size : null) || 12;
		const pad = typeof tick_opts.padding === 'number' ? tick_opts.padding : 3;
		const lh = Math.round(size * 1.2);
		const color = Chart.defaults.color || 'rgba(0,0,0,0.6)';

		// xScale.top = bottom of the plot area (axis line level); tick labels start just below it
		const y1 = xScale.top + pad + 1;
		const y2 = y1 + lh;

		ctx.save();
		ctx.textAlign = 'center';
		ctx.textBaseline = 'top';
		ctx.fillStyle = color;

		ticks.forEach((tick, i) => {
			const x = xScale.getPixelForTick(i);
			const d = new Date(tick.value);

			// Line 1 — day name, normal weight
			ctx.font = `${size}px ${Chart.defaults.font.family}`;
			ctx.fillText(days_fr()[d.getUTCDay()], x, y1);

			// Line 2 — "d month" in bold (e.g. "12 avr.")
			ctx.font = `bold ${size}px ${Chart.defaults.font.family}`;
			ctx.fillText(`${d.getUTCDate()} ${months_fr()[d.getUTCMonth()]}`, x, y2);
		});

		ctx.restore();
	}
};

/** Chart.js is deferred: it exists once the page is parsed, never when this file runs. */
function register_chart_parts() {
	if (typeof Chart === 'undefined') throw new Error('time_axis.js: Chart.js is not loaded');
	Chart._adapters._date.override(TIME_AXIS);
	Chart.register(DAY_TICK_RENDERER);
}
