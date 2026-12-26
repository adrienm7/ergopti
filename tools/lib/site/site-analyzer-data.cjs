// tools/lib/site/site-analyzer-data.cjs

/**
 * ==============================================================================
 * MODULE: Site Analyzer Data
 * DESCRIPTION:
 * What the website's generators read from the analyzer's browser bundles: the
 * engine with its corpus tables (codegen-site-layout-metrics.cjs and
 * codegen-site-data-keys.cjs), and the hotstring catalogue and the layout
 * library of the content model (codegen-site-content.cjs).
 *
 * FEATURES & RATIONALE:
 * 1. Read as the pages read them: the bundles are classic scripts, so they run
 *    in one empty context, and the model cannot disagree with the Comparer.
 * 2. Fail fast: a layout of the registry the library does not hold stops the
 *    build.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../repo-paths.cjs');

/** The analyzer's engine, the script the Comparer runs. */
const ANALYZER_ENGINE = repoPaths.rel('analyzer', 'src', 'common', 'analysis_engine.js');

/** How many entries of each hotstring section the model quotes as examples. */
const HOTSTRING_EXAMPLES = 6;

// ===========================
// ======= 1/ Readers =======
// ===========================

/**
 * Reads a repository text file.
 * @param {string} rel Its repository-relative path.
 * @returns {string} The text.
 * @throws {Error} When the file is missing.
 */
function readText(rel) {
	const file = path.join(repoPaths.REPO_ROOT, rel);
	if (!fs.existsSync(file)) throw new Error(`${rel}: missing`);
	return fs.readFileSync(file, 'utf8');
}

/**
 * Runs classic scripts in one empty context, as a page loads them.
 * @param {string[]} rels Their repository-relative paths, in load order.
 * @returns {object} The context, holding their globals.
 */
function runScripts(rels) {
	const sandbox = {};
	vm.createContext(sandbox);
	for (const rel of rels) vm.runInContext(readText(rel), sandbox, { filename: rel });
	return sandbox;
}

/**
 * Loads the analyzer as the Comparer page does, with the corpus tables asked for.
 * @param {string[]} corpusIds The built-in corpora to load.
 * @returns {{engine: object, data: object, tables: Record<string, object>}} The engine,
 *   its data and the n-gram table of each corpus.
 * @throws {Error} On a corpus without its generated table.
 */
function loadAnalyzer(corpusIds) {
	const sandbox = runScripts([
		repoPaths.rel('analyzer', '_generated/analysis_data.js'),
		ANALYZER_ENGINE,
		...corpusIds.map((id) => repoPaths.rel('analyzer', `_generated/corpus_${id}.js`))
	]);
	const value = (name) => vm.runInContext(name, sandbox);
	const tables = corpusIds.length ? value('LAYOUT_ANALYSIS_CORPORA') : {};
	for (const id of corpusIds) if (!tables[id]) throw new Error(`${id}: no n-gram table`);
	return { engine: value('LAYOUT_ANALYSIS'), data: value('LAYOUT_ANALYSIS_DATA'), tables };
}

// ==============================
// ======= 2/ Hotstrings =======
// ==============================

/**
 * The hotstring families and sections a user can enable, with examples.
 * @returns {object} The catalogue summary.
 */
function hotstrings() {
	const rel = repoPaths.rel('analyzer', '_generated/hotstring_catalogue.js');
	const catalogue = JSON.parse(JSON.stringify(runScripts([rel]).LAYOUT_HOTSTRING_CATALOGUE));
	const families = new Map();
	for (const section of catalogue.sections) {
		if (!families.has(section.group)) families.set(section.group, []);
		families.get(section.group).push({
			id: section.id,
			section: section.section,
			language: section.language,
			label: section.label.en,
			priority: section.priority,
			count: section.entries.length,
			examples: section.entries
				.slice(0, HOTSTRING_EXAMPLES)
				.map(([trigger, output]) => ({ trigger, output }))
		});
	}
	return {
		source: rel,
		marker: catalogue.marker,
		terminators: catalogue.terminators.map((terminator) => terminator.key),
		total: catalogue.sections.reduce((sum, section) => sum + section.entries.length, 0),
		families: [...families].map(([id, sections]) => ({
			id,
			languages: [...new Set(sections.map((section) => section.language).filter(Boolean))].sort(),
			count: sections.reduce((sum, section) => sum + section.count, 0),
			sections
		}))
	};
}

// ===========================
// ======= 3/ Layouts =======
// ===========================

/**
 * The layout registry: each layout with its variants and layers.
 * @returns {object[]} The layouts.
 */
function layouts() {
	const indexRel = repoPaths.rel('layouts.registry', 'index.json');
	const index = JSON.parse(readText(indexRel));
	const analysis = layoutLibrary();
	return index.layouts.map((layout) => {
		const analysed = analysis.get(layout.id);
		if (!analysed) throw new Error(`${indexRel}: ${layout.id} is not in the analyzer library`);
		const levels = [0, 1, 2, 3].filter((level) =>
			Object.values(analysed.rows).some((cell) => cell[level] !== null && cell[level] !== undefined)
		);
		return {
			id: layout.id,
			name: layout.name,
			family: layout.family,
			version: layout.version,
			author: layout.author,
			licence: layout.licence,
			homepage: layout.homepage,
			languages: layout.languages,
			variants: layout.variants,
			platforms: layout.platforms,
			keycode_convention: layout.keycode_convention,
			layers: levels.map((level) => analysis.layerIds[level]),
			dead_keys: Object.keys(analysed.dead || {}).length,
			keys: Object.keys(analysed.rows).length
		};
	});
}

/**
 * The analyzer's layout library, by id, loaded as the Comparer loads it.
 * @returns {Map<string, object> & {layerIds: string[]}} The layouts.
 */
function layoutLibrary() {
	const { engine } = loadAnalyzer([]);
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	library.layerIds = [...engine.LAYER_IDS];
	return library;
}

module.exports = Object.freeze({ ANALYZER_ENGINE, readText, loadAnalyzer, hotstrings, layouts });
