// _shared/ui/metrics_numbers.js

/**
 * ==============================================================================
 * MODULE: Numbers of the Metrics Windows
 * DESCRIPTION:
 * Writes a number, a percentage and a duration as the interface language does,
 * for both metrics windows. Pure functions: each returns plain text.
 * ==============================================================================
 */

/**
 * The page's own locale for numbers: the interface language the host seeded
 * (window._i18n_locale), the one the dates already follow. Every number was
 * formatted in French (thin-space thousands, decimal comma, « Md ») whatever
 * the interface language (MET-07).
 * @returns {string|undefined} A BCP 47 tag, or undefined before any seed.
 */
function number_locale() {
	return typeof window !== 'undefined' && window._i18n_locale ? window._i18n_locale : undefined;
}

// Building a formatter costs far more than using it, and a view writes hundreds
// of values: one of each kind is kept.
const locale_formatters = new Map();

/** The formatter of a kind in the interface language. */
function locale_formatter(Kind, options) {
	const key = `${number_locale()} ${JSON.stringify(options)}`;
	if (!locale_formatters.has(key)) locale_formatters.set(key, new Kind(number_locale(), options));
	return locale_formatters.get(key);
}

/** A number of the interface language, with a fixed count of decimals. */
function number_text(value, digits = 0) {
	return locale_formatter(Intl.NumberFormat, {
		minimumFractionDigits: digits,
		maximumFractionDigits: digits
	}).format(value);
}

/** A percentage of the interface language, its sign placed as the language does. */
function percent_text(value, digits = 1) {
	return locale_formatter(Intl.NumberFormat, {
		style: 'percent',
		minimumFractionDigits: digits,
		maximumFractionDigits: digits
	}).format(value / 100);
}

/** A duration as people say it: 2 h 08, 4 min 36 s, 8 s, 350 ms. */
function duration_text(ms) {
	const NBSP = '\u00A0';
	if (ms < 1000) return `${Math.round(ms)}${NBSP}ms`;
	const seconds = Math.round(ms / 1000);
	if (seconds < 60) return `${seconds}${NBSP}s`;
	const [minutes, rest] = [Math.floor(seconds / 60), seconds % 60];
	if (minutes < 60) return `${minutes}${NBSP}min${rest ? `${NBSP}${rest}${NBSP}s` : ''}`;
	return `${number_text(Math.floor(minutes / 60))}${NBSP}h${NBSP}${String(minutes % 60).padStart(2, '0')}`;
}
