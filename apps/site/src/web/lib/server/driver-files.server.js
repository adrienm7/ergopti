// apps/site/src/web/lib/server/driver-files.server.js

/**
 * ==============================================================================
 * MODULE: Driver Files
 * DESCRIPTION:
 * Reads the data files the app itself ships, at build time.
 * ==============================================================================
 */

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
	return products.fillCatalogue(readJson(resolve(LOCALES_ROOT, `${code}.json`)));
}
