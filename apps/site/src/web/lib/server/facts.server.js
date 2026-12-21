// apps/site/src/web/lib/server/facts.server.js

/**
 * ==============================================================================
 * MODULE: Site Facts — Build-Time Figures
 * DESCRIPTION:
 * Every count and version the site prints, read from the repository during
 * the prerender: the layouts of the registry, the analyzer's library, corpora
 * and metrics, the hotstring catalogue, the app's settings inventory and the
 * app's languages. A page never types a number that the code already knows.
 *
 * FEATURES & RATIONALE:
 * 1. One function per source, each reading the file the product itself
 *    reads, so a figure changes with the product.
 * 2. Fail fast: a missing or malformed source stops the build rather than
 *    printing a stale or zero figure.
 * ==============================================================================
 */

import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import vm from 'node:vm';
import { layoutComparison } from './layoutMetrics.server.js';

const ROOT = process.cwd();
const require = createRequire(resolve(ROOT, 'package.json'));
const repoPaths = require('#paths');
const products = require(resolve(ROOT, 'tools/lib/products.cjs'));

/** @type {ReturnType<typeof compute> | null} */
let cache = null;

/**
 * Read and parse a JSON file, failing the build on malformed input.
 * @param {string} path Absolute path.
 * @returns {any} The parsed document.
 */
function readJson(path) {
	return JSON.parse(readFileSync(path, 'utf8'));
}

/**
 * Evaluate a generated classic script and return one of its globals.
 * @param {string} path Absolute path of the script.
 * @param {string} name The global it defines.
 * @returns {any} The global's value.
 * @throws {Error} When the script does not define it.
 */
function scriptGlobal(path, name) {
	const sandbox = {};
	vm.createContext(sandbox);
	vm.runInContext(readFileSync(path, 'utf8'), sandbox, { filename: path });
	const value = vm.runInContext(`typeof ${name} === 'undefined' ? undefined : ${name}`, sandbox);
	if (value === undefined) throw new Error(`facts: ${path} does not define ${name}`);
	return value;
}

/**
 * Gather every figure.
 * @returns {object} The figures, grouped by product.
 */
function compute() {
	const registry = readJson(repoPaths.abs('layouts.registry', 'index.json'));
	const layout = registry.layouts.find((entry) => entry.id === 'ergopti');
	if (!layout) throw new Error('facts: the registry has no ergopti layout');
	const analysis = scriptGlobal(
		repoPaths.abs('analyzer', '_generated/analysis_data.js'),
		'LAYOUT_ANALYSIS_DATA'
	);
	const catalogue = scriptGlobal(
		repoPaths.abs('analyzer', '_generated/hotstring_catalogue.js'),
		'LAYOUT_HOTSTRING_CATALOGUE'
	);
	const corpora = readJson(repoPaths.abs('analyzer', 'catalog/common/corpora.json')).corpora;
	// The app's settings inventory sits beside its pages, under the app's route.
	const appRoute = products.manifest.products.app.current.route;
	const settings = readJson(
		resolve(repoPaths.abs('site.routes'), appRoute, 'feature-inventory.json')
	);
	const locales = readJson(
		resolve(ROOT, 'packages/services/i18n/catalog/common/locale_order.json')
	);
	const hotstrings = catalogue.sections.reduce((sum, section) => sum + section.entries.length, 0);
	return {
		layout: {
			version: layout.version,
			license: layout.licence,
			platforms: layout.platforms,
			variants: registry.layouts.filter((entry) => entry.family === layout.family).length
		},
		registry: { layouts: registry.layouts.length },
		analyzer: {
			layouts: analysis.layouts.length,
			corpora: corpora.length,
			metrics: layoutComparison().metricCount
		},
		hotstrings: { entries: hotstrings, sections: catalogue.sections.length },
		app: {
			settings: settings.length,
			locales: locales.order.length
		}
	};
}

/**
 * The site's figures for this build, computed on first use.
 * @returns {ReturnType<typeof compute>} The figures.
 */
export function siteFacts() {
	cache ??= compute();
	return cache;
}
