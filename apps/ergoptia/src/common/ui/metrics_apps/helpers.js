// common/ui/metrics_apps/helpers.js
/**
 * ==============================================================================
 * MODULE: Helpers of the Screen-Time Window
 * DESCRIPTION:
 * The state the whole window reads, the identity of the application types, and
 * how a duration and a date are written.
 *
 * FEATURES & RATIONALE:
 * 1. A type is a stable id, never its translated label: a user who switches
 *    language keeps their own types.
 * 2. No colour here: every drawing wears the hue of its view (answer_page.css).
 * ==============================================================================
 */

// Shared i18n helper — reads from window._i18n_strings populated by i18n.js.
function _t(key) {
	return (window._i18n_strings && window._i18n_strings[key]) || key;
}

/**
 * Reads a system KPI the host may be unable to measure. A count from any device
 * shows as is; a zero this host cannot measure shows « — » and the reason the
 * host gave (driver_meta.unmeasured), never a zero that reads as measured.
 * @param {number} count Aggregated count across devices.
 * @param {string|undefined} reason i18n key naming why this host cannot measure it.
 * @param {string} measuredDetail i18n key shown under a nonzero count.
 * @returns {{value: string, detail: string}} The card's value and detail lines.
 */
function systemKpiReading(count, reason, measuredDetail) {
	if (count > 0) return { value: String(count), detail: _t(measuredDetail) };
	if (reason) return { value: '—', detail: _t(reason) };
	return { value: '0', detail: '—' };
}

let manifestData = window.ManifestData || {};
let userCategories = window.UserCategories || {};
let appIcons = window.AppIcons || {};
let currentSelectedDate = null;
let currentPeriod = 'week';
// One calendar-length owner for period queries and their previous-period comparison.
const METRICS_PERIOD_DAYS = Object.freeze({
	day: 1,
	week: 7,
	month: 30,
	year: METRICS_CALENDAR_YEAR_DAYS
});
// #53 — null means "all categories enabled"; otherwise a Set of allowed cats.
let currentCategoryFilter = null;
// #54 — null means "all weekdays enabled"; otherwise a Set of allowed dows (0=Mon..6=Sun).
let currentWeekdayFilter = null;
// #55 — when true, the comparator panel computes stats vs the equivalent
// previous period and shows the delta.
let currentCompareEnabled = false;
// Keep-awake counting toggle. Default OFF: awake_ms is subtracted from focus
// time so jiggler intervals don't inflate per-app stats. Toggle ON to count
// keep-awake time normally.
let currentCountAwake = false;

const safeLog = (fn, ...args) => {
	try {
		if (console && typeof console[fn] === 'function') console[fn](...args);
	} catch (e) {}
};

const NBSP = '\u00A0';

function $id(id) {
	try {
		return document.getElementById(id);
	} catch (e) {
		return null;
	}
}

// ===================================
// ===================================
// ======= 1/ Helper Functions =======
// ===================================
// ===================================

// Map macOS LSApplicationCategoryType (English) → stable i18n id matching
// common/core/i18n/data/locales/<code>.json app_category.* keys.
const CATEGORY_ID_MAP = {
	Productivity: 'productivity',
	'Social networking': 'social',
	Games: 'games',
	Entertainment: 'entertainment',
	Utilities: 'utility',
	Education: 'education',
	Finance: 'finance',
	Business: 'business',
	'Graphics design': 'graphics_design',
	Photography: 'photography',
	Video: 'video',
	Music: 'music',
	Medical: 'medical',
	'Health fitness': 'health',
	Lifestyle: 'lifestyle',
	News: 'news',
	Weather: 'weather',
	Sports: 'sports',
	Travel: 'travel',
	Navigation: 'navigation',
	Reference: 'reference',
	'Developer tools': 'development',
	Unknown: 'general'
};
const CATEGORY_IDS = new Set(Object.values(CATEGORY_ID_MAP));

// Reverse map (any locale label → stable id), populated lazily by translateCategory
// so getCategoryColor can resolve a translated label back to its id.
const _labelToId = {};

// Pre-seed the French legacy labels so existing user categories stored with
// the old hardcoded French strings still resolve to the correct id.
const _FRENCH_LEGACY_LABELS = {
	Productivité: 'productivity',
	'Réseaux sociaux': 'social',
	Jeux: 'games',
	Divertissement: 'entertainment',
	Utilitaires: 'utility',
	Éducation: 'education',
	Finance: 'finance',
	Business: 'business',
	'Design graphique': 'graphics_design',
	Photographie: 'photography',
	Vidéo: 'video',
	Musique: 'music',
	Médical: 'medical',
	'Santé & Forme': 'health',
	'Style de vie': 'lifestyle',
	Actualités: 'news',
	Météo: 'weather',
	Sport: 'sports',
	Voyage: 'travel',
	Navigation: 'navigation',
	Références: 'reference',
	Développement: 'development',
	Général: 'general'
};

// Every localised spelling of the default category, from the generated alias
// data (tools/build/gen-metrics-category-aliases.cjs). app_categories.json stores
// the spelling of the language active when it was written, so a user who changed
// language holds an older one: all fold into the canonical 'general' id instead of
// showing as a custom category. A page without the data would orphan them, so it
// fails here rather than falling back to a partial list.
if (!Array.isArray(window.GeneralCategoryAliases))
	throw new Error('metrics_general_category_aliases.js must load before helpers.js');
const _GENERAL_CATEGORY_ALIASES = new Set(window.GeneralCategoryAliases);

/**
 * Resolves a preset to its stable i18n id while preserving custom category text.
 * Accepts an English macOS category, a French legacy label, or an already-stable id.
 * @param {string} catName
 * @returns {string} Preset id or custom text; empty/invalid input defaults to 'utility'.
 */
function categoryToId(catName) {
	if (typeof catName !== 'string' || !catName.trim()) return 'utility';
	// Direct English → id
	if (Object.prototype.hasOwnProperty.call(CATEGORY_ID_MAP, catName))
		return CATEGORY_ID_MAP[catName];
	// French legacy label → id (backward compat with existing user categories)
	if (Object.prototype.hasOwnProperty.call(_FRENCH_LEGACY_LABELS, catName))
		return _FRENCH_LEGACY_LABELS[catName];
	// Already a stable id?
	if (CATEGORY_IDS.has(catName)) return catName;
	// Reverse cache populated by previous translateCategory calls
	if (Object.prototype.hasOwnProperty.call(_labelToId, catName)) return _labelToId[catName];
	// The default category as written under any other UI language
	if (_GENERAL_CATEGORY_ALIASES.has(catName)) return 'general';
	return catName;
}

function translateCategory(catName) {
	const id = categoryToId(catName);
	// Custom text is already a display label, not a locale catalogue key.
	if (!CATEGORY_IDS.has(id)) return id;
	const label = _t('app_category.' + id);
	_labelToId[label] = id;
	return label;
}

const postBridge = makeHostBridge('metrics_apps_bridge');

const MINUTE_MS = 60000;
const HOUR_MS = 3600000;
// An axis divides then multiplies a duration: 7.3 h must not lose its last minute.
const FLOAT_DUST = 1e-6;

/** Adds to `times` a stay of `left` milliseconds that has lasted until `now`, from the present hour backwards. */
function addLastTime(times, left, now) {
	let room = now.getMinutes() * MINUTE_MS + now.getSeconds() * 1000;
	for (let hour = now.getHours(); hour >= 0 && left > 0; hour--) {
		const name = String(hour).padStart(2, '0');
		const more = Math.min(left, Math.max(0, room - (times[name] || 0)));
		if (more > 0) times[name] = (times[name] || 0) + more;
		left -= more;
		room = HOUR_MS;
	}
}

/**
 * The time an application was in front in each hour of one day.
 * A day written before the hours were kept shares its total by the characters typed. Today, the stay under way is in the
 * total alone until it ends: it is what came last.
 * @param {Object} app - One application of one day of the manifest.
 * @param {string} dateKey - That day, YYYY-MM-DD.
 * @param {Date} [now]
 * @returns {Record<string, number>} Milliseconds by hour, « 00 » to « 23 ».
 */
function hourTimesOf(app, dateKey, now = new Date()) {
	const times = Object.create(null);
	const hours = Object.entries(app.hourly || {});
	let known = 0;
	let characters = 0;
	for (const [hour, { time_ms, c }] of hours) {
		times[hour] = Number(time_ms) || 0;
		known += times[hour];
		characters += Number(c) || 0;
	}
	const total = Number(app.app_time_ms) || 0;
	if (dateKey === formatMetricsDateKey(metricsLocalDayOrdinal(now)))
		addLastTime(times, total - known, now);
	else if (known === 0 && characters > 0)
		for (const [hour, { c }] of hours) times[hour] = ((Number(c) || 0) / characters) * total;
	return times;
}

/** A duration to the minute, the finest a screen time is read at: 2 h 08, 7 min; under a minute, its seconds. */
function formatDuration(ms) {
	const value = Number(ms) || 0;
	if (value >= MINUTE_MS)
		return duration_text(Math.floor(value / MINUTE_MS + FLOAT_DUST) * MINUTE_MS);
	return value > 0 ? duration_text(value) : `0${NBSP}min`;
}

/**
 * The unit an axis of durations is drawn in: hours, or minutes under one hour.
 * @param {number[]} values - In milliseconds.
 * @returns {{of: function(number): number, format: function(number): string, axis: function(number): string}}
 */
function durationScale(values) {
	const hours = Math.max(0, ...values) >= HOUR_MS;
	const unit = hours ? HOUR_MS : MINUTE_MS;
	const digits = (value) => [0, 1].find((count) => Number.isInteger(value * 10 ** count)) ?? 2;
	return {
		of: (ms) => ms / unit,
		format: (value) => formatDuration(value * unit),
		axis: (value) => `${number_text(value, digits(value))}${NBSP}${hours ? 'h' : 'min'}`
	};
}

function formatDisplayDate(dateStr) {
	const ts = parseDateKey(dateStr);
	if (isNaN(ts)) return dateStr;
	const d = new Date(ts);
	return `${String(d.getUTCDate()).padStart(2, '0')}/${String(d.getUTCMonth() + 1).padStart(2, '0')}/${d.getUTCFullYear()}`;
}
