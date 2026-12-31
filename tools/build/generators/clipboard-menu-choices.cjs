// tools/build/generators/clipboard-menu-choices.cjs

/**
 * ==============================================================================
 * MODULE: Clipboard Menu Choices
 * DESCRIPTION:
 * The values the menu offers for each limit of the clipboard history. They are
 * those of clipboard.json, which the phones and the computers share, so a limit
 * is never written a second time for the menu (build-menu-manifest.js).
 * ==============================================================================
 */

'use strict';

/** A whole number with its thousands apart, the same in every language. */
const grouped = (value) => String(value).replace(/\B(?=(\d{3})+$)/g, '\u202f');

const VALUE = 'menu.clipboard_history.value.';
const NO_LIMIT = { 0: 'no_limit' };
const DAYS = { 1: 'day', 7: 'week', 30: 'month', 365: 'year' };
const MINUTES = {
	1: 'minute',
	10: 'ten_minutes',
	60: 'hour',
	1440: 'day',
	10080: 'week',
	[-1]: 'as_others'
};

/**
 * Projects one limit of the clipboard history: the values clipboard.json offers,
 * which the feature must repeat, named by a duration or counted in a unit.
 * @param {string} key The configuration key of the limit.
 * @param {(rules: object) => {list: object[], usual: number}} read The list and the default in clipboard.json.
 * @param {object} words The key of each value that is a word.
 * @param {() => object} readRules Reads clipboard.json.
 * @param {string} [unit] The key of the unit that follows every other value.
 */
function limitChoices(key, read, words, readRules, unit) {
	return {
		path: key,
		project(feature) {
			const { list, usual } = read(readRules());
			// « Off » is the switch of the history, not one of its durations.
			const values = list.map((entry) => entry.count).filter((value) => value !== -1 || words[-1]);
			if (
				feature?.type !== 'number' ||
				// The feature lists them ascending, the menu in the order of clipboard.json.
				JSON.stringify(feature.preset_values) !==
					JSON.stringify([...values].sort((a, b) => a - b)) ||
				feature.default !== usual ||
				feature.recommended !== usual
			)
				throw new Error(`${key}: the presets and the default are those of clipboard.json`);
			return values.map((value) => {
				if (words[value]) return { value, i18n: VALUE + words[value] };
				if (!unit) throw new Error(`${key}: no word names ${value}`);
				return { value, i18n: VALUE + unit, label_prefix: `${grouped(value)} ` };
			});
		}
	};
}

const MINUTE_MS = 60000;
const MEGABYTE = 1024 * 1024;
const LIMITS = {
	days: [(r) => ({ list: r.days, usual: r.usualDays }), { ...DAYS, ...NO_LIMIT }],
	most: [(r) => ({ list: r.counts, usual: r.most }), NO_LIMIT, 'copies'],
	longest: [(r) => ({ list: r.lengths, usual: r.longest }), {}, 'characters'],
	heaviest: [(r) => ({ list: r.weights, usual: r.heaviest }), {}, 'characters'],
	code_minutes: [(r) => ({ list: r.codeMinutes, usual: r.codeMs / MINUTE_MS }), MINUTES],
	sensitive_minutes: [
		(r) => ({ list: r.sensitiveMinutes, usual: r.sensitiveMs / MINUTE_MS }),
		{ ...MINUTES, 0: 'never' }
	],
	pictures_most: [
		(r) => ({ list: r.pictureCounts, usual: r.pictures.usualCount }),
		NO_LIMIT,
		'pictures'
	],
	pictures_days: [
		(r) => ({ list: r.pictureDays, usual: r.pictures.usualDays }),
		{ ...DAYS, ...NO_LIMIT }
	],
	picture_megabytes: [
		(r) => ({ list: r.pictureSizes, usual: r.pictures.heaviest / MEGABYTE }),
		NO_LIMIT,
		'megabytes'
	],
	pictures_megabytes: [
		(r) => ({ list: r.pictureTotals, usual: r.pictures.heaviestTogether / MEGABYTE }),
		NO_LIMIT,
		'megabytes'
	]
};
/**
 * The choice registries of the clipboard history, for a menu row to name.
 * @param {() => object} readRules Reads clipboard.json, when a row is projected.
 * @returns {Record<string, {path: string, project: (feature: object) => object[]}>}
 */
function clipboardRegistries(readRules) {
	return Object.fromEntries(
		Object.entries(LIMITS).map(([id, [read, words, unit]]) => [
			`clipboard.${id}`,
			limitChoices(`clipboard.${id}`, read, words, readRules, unit)
		])
	);
}

module.exports = { clipboardRegistries };
