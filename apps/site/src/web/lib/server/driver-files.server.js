// apps/site/src/web/lib/server/driver-files.server.js

/**
 * ==============================================================================
 * MODULE: Driver Files
 * DESCRIPTION:
 * Reads the data files the app itself ships, at build time.
 * ==============================================================================
 */

import { withFrenchSpaces } from '../i18n/core.js';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const fromRoot = createRequire(resolve(process.cwd(), 'package.json'));

/** The repository's path resolver, declared by the root's package.json. */
export const repoPaths = fromRoot('#paths');
// The driver catalogues name the products through {@app}, {@layout}... placeholders.
const products = fromRoot('#products');
const LOCALES_ROOT = repoPaths.abs('ergoptia.shared', 'core/i18n/data/locales');

/**
 * Read and parse a JSON file, failing the build loudly on malformed input.
 * @param {string} path - Absolute path of the JSON file.
 * @returns {any} The parsed document.
 */
export function readJson(path) {
	return JSON.parse(readFileSync(path, 'utf-8'));
}

/**
 * Read one driver locale catalogue with its product names filled, as the
 * drivers read it ({@app}, {@layout}... from manifest/products.json).
 * @param {string} code - Locale code.
 * @returns {Record<string, unknown>} The filled catalogue.
 */
export function readLocale(code) {
	const texts = products.fillCatalogue(readJson(resolve(LOCALES_ROOT, `${code}.json`)));
	return code === 'fr' ? withFrenchSpaces(texts) : texts;
}

/**
 * A text of the app in another of its languages, found by its English words.
 * @param {string} english The English text, such as why a system lacks a setting.
 * @param {string} [language] A locale code of the app; English when omitted.
 * @returns {string} The text in that language.
 * @throws {Error} When the app has no such text.
 */
export function appText(english, language = 'en') {
	if (language === 'en') return english;
	const found = Object.entries(readLocale('en')).find(([, text]) => text === english);
	if (!found) throw new Error(`site: the app has no text « ${english} »`);
	return readLocale(language)[found[0]];
}
