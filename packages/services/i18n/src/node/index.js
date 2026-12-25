// packages/services/i18n/src/node/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/i18n (translator, the installed entry)
 * DESCRIPTION:
 * The interface strings of the app in every language, read in Node: the cascade
 * of core.lua (the chosen language, then English, then French) for a tool or a
 * port that is no driver and no page.
 *
 * FEATURES & RATIONALE:
 * 1. A language file is read when it is first needed: they weigh 0.7 MB each.
 * 2. Names stay with the caller: a string names a product through {@app}, which
 *    is filled from the names given, and refused when one is missing, as the
 *    drivers do.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const ROOT = path.join(__dirname, '..', '..');
/** Where a string goes when the chosen language lacks it. */
const FALLBACKS = Object.freeze(['en', 'fr']);
const NAME = /\{@([a-z][a-z0-9_]*)\}/gi;

/** @param {string} file @returns {any} A JSON file of the package. */
function readJson(file) {
	return JSON.parse(fs.readFileSync(path.join(ROOT, file), 'utf8'));
}

/**
 * Lists the languages, in the order a menu shows them.
 * @returns {{code: string, name: string, flag: string}[]} Each with its own name for itself.
 */
function listLocales() {
	const { order } = readJson('catalog/common/locale_order.json');
	const { locales } = readJson('catalog/common/locale_names.json');
	return order.map((/** @type {string} */ code) => ({ code, ...locales[code] }));
}

/**
 * Creates the reader of one language.
 * @param {string} code A code of listLocales().
 * @param {{names?: Record<string, string>}} [options] names: what {@app}, {@layout} and the
 *   other product names become.
 * @returns {{has: (key: string) => boolean, get: (key: string) => string}} has: whether the
 *   key exists; get: its string, or the key itself when no language has it.
 * @throws {Error} On an unknown language.
 */
function createTranslator(code, { names = {} } = {}) {
	if (!listLocales().some((locale) => locale.code === code))
		throw new Error(`@ergopti/i18n: unknown language « ${code} »`);
	/** @type {Map<string, Record<string, string>>} */
	const read = new Map();
	const strings = (/** @type {string} */ locale) => {
		if (!read.has(locale)) read.set(locale, readJson(`locales/${locale}.json`));
		return read.get(locale);
	};
	const find = (/** @type {string} */ key) => {
		for (const locale of new Set([code, ...FALLBACKS])) {
			const value = strings(locale)[key];
			if (typeof value === 'string' && value !== '') return value;
		}
		return null;
	};
	return {
		has: (key) => find(key) !== null,
		get: (key) =>
			(find(key) ?? key).replace(NAME, (_, name) => {
				if (names[name] === undefined) throw new Error(`@ergopti/i18n: no name for {@${name}}`);
				return names[name];
			})
	};
}

module.exports = { listLocales, createTranslator };
