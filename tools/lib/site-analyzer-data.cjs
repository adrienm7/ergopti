// tools/lib/site-analyzer-data.cjs

/**
 * ==============================================================================
 * MODULE: Site Analyzer Data
 * DESCRIPTION:
 * The two parts of the website's content model that come from the analyzer's
 * browser bundles: the hotstring catalogue the Comparer reads and the layout
 * library it analyses. codegen-site-content.cjs writes both into the model.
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
const repoPaths = require('./repo-paths.cjs');

/** How many entries of each hotstring section the model quotes as examples. */
const HOTSTRING_EXAMPLES = 6;

// ===========================
// ======= 1/ Readers =======
// ===========================

/** Reads a repository file that must exist. */
function readText(rel) {
	return fs.readFileSync(path.join(repoPaths.REPO_ROOT, rel), 'utf8');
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
	const sandbox = runScripts([
		repoPaths.rel('analyzer', '_generated/analysis_data.js'),
		repoPaths.rel('analyzer', 'src', 'common', 'analysis_engine.js')
	]);
	const engine = vm.runInContext('LAYOUT_ANALYSIS', sandbox);
	const library = new Map(engine.libraryLayouts().map((layout) => [layout.id, layout]));
	library.layerIds = [...engine.LAYER_IDS];
	return library;
}

module.exports = Object.freeze({ hotstrings, layouts });
