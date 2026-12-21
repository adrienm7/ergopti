// tools/codegen/codegen-site-layout-metrics.cjs

/**
 * ==============================================================================
 * MODULE: Site Layout Metrics Generator
 * DESCRIPTION:
 * Writes apps/site/src/web/content/data/_generated/layout_metrics.json, the metrics the
 * website's layout comparison shows: each layout of the content catalogue's
 * selection measured on each of its English and French corpora by the
 * analyzer the Comparer runs (@ergopti/analyzer, default settings), with each
 * metric's unit, direction and English name.
 *
 * FEATURES & RATIONALE:
 * 1. Computed, never typed: every number comes from analyse() on the
 *    committed n-gram tables, so a change of the engine, a layout or a corpus
 *    reaches the site through the drift gate.
 * 2. The Comparer's own figures: the same library, the same default
 *    keyboard and weights, rounded to the digits the Comparer displays
 *    (metricDigits), so the site and the Lab never disagree.
 * 3. Honest gaps: a layout that cannot type a corpus's characters carries the
 *    engine's « incomplete » verdict and its unsupported share, instead of
 *    being dropped or ranked as if complete.
 * 4. Fail fast: an id the library or the corpus list lacks stops the build.
 *
 * USAGE:
 *   node tools/codegen/codegen-site-layout-metrics.cjs          write the dataset
 *   node tools/codegen/codegen-site-layout-metrics.cjs --check  fail when it is stale
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs');

const ROOT = repoPaths.REPO_ROOT;

/** The hand-edited selection of layouts and corpora. */
const SELECTION = repoPaths.rel('site', 'content/data/catalog/layout_metrics_selection.json');

/** The dataset this generator writes. */
const OUTPUT = repoPaths.rel('site', 'content/data/_generated/layout_metrics.json');

/** The schema version of the dataset; bump it on a breaking change of its shape. */
const SCHEMA_VERSION = 1;

/** The digits of the overall mark, an index where QWERTY reads 100. */
const MARK_DIGITS = 1;

/** The digits of a finger's share of the presses, in percent. */
const FINGER_SHARE_DIGITS = 2;

/**
 * Reads a repository text file.
 * @param {string} rel Its path.
 * @returns {string} The text.
 * @throws {Error} When the file is missing.
 */
function read(rel) {
	const file = path.join(ROOT, rel);
	if (!fs.existsSync(file)) throw new Error(`${rel}: missing`);
	return fs.readFileSync(file, 'utf8');
}

/**
 * Rounds a value to a number of decimals, keeping a non-number as is.
 * @param {number} value The value.
 * @param {number} digits The decimals.
 * @returns {number} The rounded value.
 */
function round(value, digits) {
	if (typeof value !== 'number' || !Number.isFinite(value)) return value;
	const factor = 10 ** digits;
	return Math.round(value * factor) / factor;
}

/**
 * Loads the analyzer as the Comparer page does, with the corpus tables asked for.
 * @param {string[]} corpusIds The built-in corpora to load.
 * @returns {{engine: object, data: object, tables: Record<string, object>}} The engine,
 *   its data and the n-gram table of each corpus.
 * @throws {Error} On a corpus without its generated table.
 */
function loadAnalyzer(corpusIds) {
	const sandbox = {};
	vm.createContext(sandbox);
	for (const rel of [
		repoPaths.rel('analyzer', '_generated/analysis_data.js'),
		repoPaths.rel('analyzer', 'src/common/analysis_engine.js')
	])
		vm.runInContext(read(rel), sandbox, { filename: rel });
	for (const id of corpusIds) {
		const rel = repoPaths.rel('analyzer', `_generated/corpus_${id}.js`);
		vm.runInContext(read(rel), sandbox, { filename: rel });
	}
	const tables = vm.runInContext('LAYOUT_ANALYSIS_CORPORA', sandbox);
	for (const id of corpusIds) if (!tables[id]) throw new Error(`${id}: no n-gram table`);
	return {
		engine: vm.runInContext('LAYOUT_ANALYSIS', sandbox),
		data: vm.runInContext('LAYOUT_ANALYSIS_DATA', sandbox),
		tables
	};
}

/**
 * Builds the dataset.
 * @returns {object} The dataset.
 * @throws {Error} On an unknown layout or corpus id.
 */
function buildDataset() {
	const selection = JSON.parse(read(SELECTION));
	const en = products.fillCatalogue(
		JSON.parse(read(repoPaths.rel('i18n', 'data/locales/en.json')))
	);
	const { engine, data, tables } = loadAnalyzer(selection.corpora);
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	const corpusMeta = new Map(data.corpora.map((corpus) => [corpus.id, corpus]));
	for (const id of selection.layouts)
		if (!library.has(id)) throw new Error(`${SELECTION}: ${id} is not in the analyzer library`);
	for (const id of selection.corpora)
		if (!corpusMeta.has(id)) throw new Error(`${SELECTION}: ${id} is not a built-in corpus`);
	const metricIds = Object.keys(engine.METRICS);
	const metrics = metricIds.map((id) => ({
		id,
		name: en[`layout_analysis.metric.${id}`] || null,
		info: en[`layout_analysis.info.${id}`] || null,
		unit: engine.METRICS[id].unit,
		better: engine.METRICS[id].better,
		digits: engine.metricDigits(id)
	}));
	const corpora = selection.corpora.map((id) => {
		const meta = corpusMeta.get(id);
		const table = engine.prepareNgrams(tables[id]);
		return {
			id,
			title: meta.title,
			language: meta.language,
			kind: meta.kind,
			licence: meta.licence,
			attribution: meta.attribution,
			url: meta.url,
			results: selection.layouts.map((layoutId) => {
				const result = engine.analyse(library.get(layoutId), table, {});
				return {
					layout: layoutId,
					mark: round(result.score.mark, MARK_DIGITS),
					incomplete: result.incomplete,
					// Each finger's share of the non-thumb presses, in % (analyzer finger ids).
					finger_shares: Object.fromEntries(
						Object.entries(result.fingerShares).map(([finger, share]) => [
							finger,
							round(share, FINGER_SHARE_DIGITS)
						])
					),
					metrics: Object.fromEntries(
						metricIds.map((metric) => [
							metric,
							round(result.metrics[metric], engine.metricDigits(metric))
						])
					)
				};
			})
		};
	});
	return {
		schema_version: SCHEMA_VERSION,
		generator: 'tools/codegen/codegen-site-layout-metrics.cjs',
		engine: repoPaths.rel('analyzer', 'src/common/analysis_engine.js'),
		method:
			'Each value is analyse() of the layout on the corpus n-gram table with the Comparer defaults (keyboard, weights, fingering). The mark is an index on the score where QWERTY reads 100 on that corpus: higher is better.',
		layouts: selection.layouts.map((id) => {
			const layout = library.get(id);
			return {
				id,
				name: layout.name,
				language: layout.language,
				origin: layout.origin,
				source: layout.source,
				authors: layout.authors || [],
				licence: layout.licence || null,
				url: layout.url || null
			};
		}),
		metrics,
		corpora
	};
}

/**
 * The dataset's file text.
 * @returns {string} Tab-indented JSON with a final newline.
 */
function render() {
	return `${JSON.stringify(buildDataset(), null, '\t')}\n`;
}

if (require.main === module) {
	const text = render();
	const file = path.join(ROOT, OUTPUT);
	if (process.argv.includes('--check')) {
		if (!fs.existsSync(file) || fs.readFileSync(file, 'utf8') !== text) {
			console.error(`${OUTPUT} is stale; run node tools/codegen/codegen-site-layout-metrics.cjs`);
			process.exit(1);
		}
	} else {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
}

module.exports = Object.freeze({ OUTPUT, SELECTION, SCHEMA_VERSION, buildDataset, render });
