// _shared/ui/metrics_typing/format.js

/**
 * ==============================================================================
 * MODULE: Formatting Helpers
 * DESCRIPTION:
 * Pure functions for number formatting, key sequence display, shortcut chip
 * rendering, trend SVG generation, and date utilities. No side effects or
 * DOM writes — all functions return HTML strings or plain values.
 *
 * FEATURES & RATIONALE:
 * 1. Universal Number Formatting: the interface language's grouping and
 *    decimal mark, a compact form from a million on, and a hover tooltip
 *    showing the exact value of a grouped or abbreviated number.
 * 2. Modifier Colors: Each modifier key (Cmd/Ctrl/Option/Shift/Fn) gets a
 *    distinct color to aid at-a-glance pattern recognition.
 * 3. Control Key Red Styling: Escape, arrows, Backspace, Fn keys are rendered
 *    in red to visually separate them from printable characters.
 * ==============================================================================
 */

// ===================================
// ===================================
// ======= 1/ Date & Text Utils =======
// ===================================
// ===================================

/**
 * Returns the current local date formatted as YYYY-MM-DD.
 * @returns {string} The ISO date string for today.
 */
function get_local_date_string() {
	const d = new Date();
	const yyyy = d.getFullYear();
	const mm = String(d.getMonth() + 1).padStart(2, '0');
	const dd = String(d.getDate()).padStart(2, '0');
	return `${yyyy}-${mm}-${dd}`;
}

/**
 * Formats a Date object as YYYY-MM-DD.
 * @param {Date} d - The date to format.
 * @returns {string} The ISO date string.
 */
function format_date_iso(d) {
	const yyyy = d.getFullYear();
	const mm = String(d.getMonth() + 1).padStart(2, '0');
	const dd = String(d.getDate()).padStart(2, '0');
	return `${yyyy}-${mm}-${dd}`;
}

// Alias the canonical escapeHtml from dom_utils.js for backward compatibility
// with the snake_case callers in this suite.
var escape_html = escapeHtml;

// ======================================
// ======================================
// ======= 2/ Number Formatting =======
// ======================================
// ======================================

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

/** How a number is written: every digit, or compact with one decimal. */
const NUMBER_OPTIONS = {
	exact: { maximumFractionDigits: 20 },
	compact: { notation: 'compact', maximumFractionDigits: 1 }
};

// The formatters built so far, by locale and style: a dashboard writes
// thousands of numbers and building a formatter costs far more than using it.
const number_formatters = new Map();

/**
 * The formatter of a style in the interface language.
 * @param {'exact'|'compact'} style
 * @returns {Intl.NumberFormat}
 */
function number_formatter(style) {
	const locale = number_locale();
	const key = `${style} ${locale}`;
	let formatter = number_formatters.get(key);
	if (!formatter) {
		formatter = new Intl.NumberFormat(locale, NUMBER_OPTIONS[style]);
		number_formatters.set(key, formatter);
	}
	return formatter;
}

/**
 * Formats a value in the interface language: exact below a million, compact
 * (one decimal, « 1.2M », « 1,2 M », « 1,2 Md »…) from a million on.
 * @param {number} value - A finite number.
 * @returns {{text: string, abbreviated: boolean}}
 */
function format_number_parts(value) {
	const abbreviated = Math.abs(value) >= 1_000_000;
	return { text: number_formatter(abbreviated ? 'compact' : 'exact').format(value), abbreviated };
}

/**
 * Formats a number in the interface language (plain text, no HTML).
 * Identical logic to format_number() but returns a plain string safe for use
 * in Chart.js tooltip callbacks, which render text verbatim and must not
 * receive HTML tags.
 * @param {number|string} num - The number to format.
 * @returns {string} Plain-text formatted number without any HTML markup.
 */
function format_number_plain(num) {
	if (num === null || num === undefined || isNaN(num)) return '0';
	const parsed = typeof num === 'string' ? parseFloat(num) : num;
	return format_number_parts(parsed).text;
}

/**
 * Wraps an abbreviated display value in a tooltip showing the exact number.
 * @param {string} display - The abbreviated text (e.g. "1.2M").
 * @param {number} exact   - The exact numeric value.
 * @returns {string} HTML span with tooltip.
 */
function wrap_exact_tooltip(display, exact) {
	const exact_str = number_formatter('exact').format(Number(exact));
	return `<data class="num-tooltip" value="${Number(exact)}" title="${exact_str}">${display}</data>`;
}

// Building a formatter costs far more than using it , and a view writes hundreds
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

/**
 * Formats a number in the interface language: its thousands separator and
 * decimal mark, a compact form from a million on, and the exact value in a
 * tooltip whenever the display is grouped or abbreviated.
 * @param {number|string} num - The number to format.
 * @returns {string} HTML string with formatted number (may contain a tooltip span).
 */
function format_number(num) {
	if (num === null || num === undefined || isNaN(num)) return '0';
	const parsed = typeof num === 'string' ? parseFloat(num) : num;
	const { text } = format_number_parts(parsed);
	// Tooltip only when the display groups or abbreviates the digits
	if (Math.abs(parsed) >= 1000) return wrap_exact_tooltip(text, parsed);
	return text;
}

/**
 * Chart.js tooltip title callback: formats timestamps as "lundi 14/04/2026".
 * @param {Array} context - Chart.js tooltip context array.
 * @returns {string} The French-formatted date string.
 */
const tooltipTitleCallback = (context) => {
	const days = [
		_t('ui_typing.day_0'),
		_t('ui_typing.day_1'),
		_t('ui_typing.day_2'),
		_t('ui_typing.day_3'),
		_t('ui_typing.day_4'),
		_t('ui_typing.day_5'),
		_t('ui_typing.day_6')
	];
	const d = new Date(context[0].parsed.x);
	const dayName = days[d.getUTCDay()];
	const dd = String(d.getUTCDate()).padStart(2, '0');
	const mm = String(d.getUTCMonth() + 1).padStart(2, '0');
	const yyyy = d.getUTCFullYear();
	return `${dayName} ${dd}/${mm}/${yyyy}`;
};

// ============================================
// ============================================
// ======= 3/ Key Sequence Display =======
// ============================================
// ============================================

/**
 * Converts a raw key sequence string to display HTML. Whitespace characters
 * are replaced with visual badges; [BS] becomes a red backspace icon; NBSP
 * and NNBSP get red control-key styling.
 * @param {string} str - The raw key sequence string.
 * @returns {string} HTML string ready for innerHTML.
 */
function format_display_key(str) {
	let s = escape_html(str);
	// Sentinel substitution prevents partial string replacement conflicts
	s = s.replace(/ /g, '[[SPACE]]');
	s = s.replace(/\u00A0/g, '[[NBSP]]');
	s = s.replace(/\u202F/g, '[[NNBSP]]');
	s = s.replace(/\n/g, '[[NEWLINE]]');
	s = s.replace(/\[BS\]/gi, '[[BACKSPACE]]');

	s = s.replace(
		/\[\[SPACE\]\]/g,
		`<kbd class="shortcut-chip shortcut-key-control">${_t('key_name.space')}</kbd>`
	);
	s = s.replace(/\[\[NBSP\]\]/g, '<kbd class="key-control space-badge">NBSP</kbd>');
	s = s.replace(/\[\[NNBSP\]\]/g, '<kbd class="key-control space-badge">NNBSP</kbd>');
	s = s.replace(
		/\[\[NEWLINE\]\]/g,
		'<kbd class="key-newline" style="color:var(--text-muted);">&#x21B5;</kbd>'
	);
	s = s.replace(
		/\[\[BACKSPACE\]\]/g,
		`<kbd class="shortcut-chip shortcut-key-control">${_t('key_name.backspace')}</kbd>`
	);
	return s;
}

/**
 * Renders a key sequence as a row of individual chips, one per token.
 * Used when the sequence contains special markers ([BS], [ESC], [LEFT]…) or
 * non-breaking spaces, which would otherwise produce ugly nested chips.
 * Regular sequences without special chars still use a single .mono-space chip.
 * @param {string} str - The raw sequence key string.
 * @returns {string} HTML string of adjacent chip spans.
 */
function format_seq_chips(str) {
	return key_tokens(str)
		.map((token) => {
			// Marker → look up in CONTROL_KEY_LABELS for symbol
			if (is_key_marker(token)) {
				const lower = token.toLowerCase();
				const sym = CONTROL_KEY_SYMBOLS[lower] ?? lower.toUpperCase();
				return `<kbd class="shortcut-chip shortcut-key-control">${escape_html(sym)}</kbd>`;
			}
			if (token === '\u00A0') return `<kbd class="shortcut-chip shortcut-key-control">NBSP</kbd>`;
			if (token === '\u202F') return `<kbd class="shortcut-chip shortcut-key-control">NNBSP</kbd>`;
			if (token === ' ')
				return `<kbd class="shortcut-chip shortcut-key-control">${_t('key_name.space')}</kbd>`;
			if (token === '\n') return `<kbd class="mono-space seq-space">&#x21B5;</kbd>`;
			return `<kbd class="mono-space">${escape_html(token)}</kbd>`;
		})
		.join('');
}

/**
 * Returns the parts of a shortcut string sorted in canonical modifier order:
 * Ctrl → Cmd → Option → Shift → Fn, then the non-modifier key last.
 * @param {string[]} parts - Unsorted key parts.
 * @returns {string[]} Sorted parts.
 */
function sort_modifier_parts(parts) {
	const mod_idx = (p) => {
		const i = MODIFIER_ORDER.indexOf(p.toLowerCase());
		return i >= 0 ? i : 999;
	};
	const mods = parts
		.filter((p) => MODIFIER_ORDER.includes(p.toLowerCase()))
		.sort((a, b) => mod_idx(a) - mod_idx(b));
	const keys = parts.filter((p) => !MODIFIER_ORDER.includes(p.toLowerCase()));
	return [...mods, ...keys];
}

/**
 * Converts a shortcut string (e.g. "cmd+shift+c") into colored chip HTML.
 * Each modifier gets its distinct color; control/special keys are rendered
 * in red; regular keys use the monospace style.
 * @param {string} str - The raw shortcut string.
 * @returns {string} HTML string with styled chip spans.
 */
function format_shortcut_key(str) {
	if (!str) return '';

	const pretty_map = {
		cmd: '⌘',
		ctrl: '⌃',
		alt: '⌥',
		shift: '⇧',
		fn: 'fn',
		left: '←',
		right: '→',
		up: '↑',
		down: '↓',
		enter: '⏎',
		tab: '⇥',
		backspace: '⌫',
		escape: '⎋',
		space: '␣',
		delete: '⌦',
		home: '⇱',
		end: '⇲',
		pageup: '⇞',
		pagedown: '⇟'
	};

	let parts = String(str)
		.split('+')
		.map((p) => p.trim())
		.filter((p) => p.length > 0);
	if (parts.length === 0) return '';

	parts = sort_modifier_parts(parts);

	return parts
		.map((part, idx) => {
			const lower = part.toLowerCase();
			const is_mod = MODIFIER_ORDER.includes(lower);
			const is_ctrl = !is_mod && CONTROL_KEY_LABELS.has(lower);
			const cfg = is_mod ? MODIFIER_CONFIG[lower] : null;

			let label = pretty_map[lower] ?? part;
			if (!pretty_map[lower] && part.length === 1) label = part.toUpperCase();

			let cls = 'shortcut-chip';
			if (is_mod && cfg) {
				cls += ' ' + cfg.color_class;
			} else if (is_ctrl) {
				// Red chip identical in structure to modifier chips for visual consistency
				cls += ' shortcut-key-control';
			} else {
				cls += ' shortcut-key';
			}

			const plus = idx < parts.length - 1 ? '<span class="shortcut-plus">+</span>' : '';
			return `<kbd class="${cls}">${escape_html(label)}</kbd>${plus}`;
		})
		.join('');
}

// ==================================
// ==================================
// ======= 4/ Trend SVG Icons =======
// ==================================
// ==================================

/**
 * Returns an SVG trend icon (up/down/stable) by running a linear regression
 * on the provided data points.
 * @param {number[]} valid_points - Array of numeric data points.
 * @returns {string} SVG HTML string.
 */
function get_trend_svg(valid_points) {
	// The arrow is an image named by its direction: its shape alone told it.
	const arrow = (direction, name, shape) =>
		`<svg class="trend-svg ${direction}" role="img" aria-label="${escape_html(name)}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">${shape}</svg>`;
	const stable_svg = arrow(
		'stable',
		_t('ui_typing.trend_stable'),
		'<line x1="5" y1="12" x2="19" y2="12"></line><polyline points="12 5 19 12 12 19"></polyline>'
	);
	const up_svg = arrow(
		'up',
		_t('ui_typing.trend_up'),
		'<line x1="7" y1="17" x2="17" y2="7"></line><polyline points="7 7 17 7 17 17"></polyline>'
	);
	const down_svg = arrow(
		'down',
		_t('ui_typing.trend_down'),
		'<line x1="7" y1="7" x2="17" y2="17"></line><polyline points="17 7 17 17 7 17"></polyline>'
	);

	if (!valid_points || valid_points.length < 2) return stable_svg;

	const n = valid_points.length;
	let sum_x = 0,
		sum_y = 0,
		sum_xy = 0,
		sum_xx = 0;
	for (let i = 0; i < n; i++) {
		sum_x += i;
		sum_y += valid_points[i];
		sum_xy += i * valid_points[i];
		sum_xx += i * i;
	}

	const denom = n * sum_xx - sum_x * sum_x;
	if (denom === 0) return stable_svg;
	const slope = (n * sum_xy - sum_x * sum_y) / denom;
	const threshold = Math.max(...valid_points) * 0.01;

	if (slope > threshold) return up_svg;
	if (slope < -threshold) return down_svg;
	return stable_svg;
}
