// tools/lib/hotstrings/hotstring-import.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Loader (Node)
 * DESCRIPTION:
 * Loads the shared hotstring import library into a vm context exactly as the
 * personal hotstrings editor loads it on Windows, macOS and Linux: the same
 * classic scripts, in the same order, so the command line and the tests run
 * the code the drivers run, not a second copy.
 *
 * FEATURES & RATIONALE:
 * 1. One script list: SCRIPTS is the order the editor's index.html declares;
 *    test-hotstring-import.cjs fails when the page and this list
 *    disagree, or when a reader under adapters/ is missing from either.
 * 2. The context gets only what a page has (TextDecoder, TextEncoder): a
 *    reader that reached for a Node module would fail here before it failed
 *    in a WebView.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const vm = require('vm');
const { shared } = require('../paths.cjs');

const UI = shared('ui');

/** The scripts of one folder below ui/, in file-name order. */
function scriptsOf(folder) {
	return fs
		.readdirSync(path.join(UI, folder))
		.filter((name) => name.endsWith('.js'))
		.sort()
		.map((name) => `${folder}/${name}`);
}

/** What several readers share, then the readers (the page declares them in that order). */
const formatScripts = () => [
	...scriptsOf('hotstring_import/adapters/parts'),
	...scriptsOf('hotstring_import/adapters')
];

/** The remap readers, in file-name order. */
const remapScripts = () => scriptsOf('remap_import/adapters');

/**
 * The modules of the import core, in load order: the vocabularies and the
 * dependencies first, core.js, which publishes them, last.
 */
const CORE_SCRIPTS = [
	...['vocabulary', 'dependencies', 'registry', 'advisor'].map((name) => `core/${name}`),
	...['bytes', 'files', 'delimited', 'spreadsheet', 'entities', 'html'].map(
		(name) => `readers/${name}`
	),
	...['plist_scanner', 'plist', 'rtf', 'table_row', 'table', 'date_dialects', 'dates'].map(
		(name) => `readers/${name}`
	),
	...['output_text', 'output', 'collector', 'translate', 'structure', 'diagnose', 'parsing'].map(
		(name) => `core/${name}`
	),
	...['names', 'plan', 'import_model', 'apply', 'revert', 'toml'].map((name) => `plan/${name}`),
	'core'
].map((name) => `hotstring_import/${name}.js`);

/** The modules of the remap core, core.js, which publishes them, last. */
const REMAP_CORE_SCRIPTS = [
	...['vocabulary', 'sexp', 'settings', 'judge', 'parsing', 'report'].map((name) => `core/${name}`),
	'core'
].map((name) => `remap_import/${name}.js`);

/** Every script the import needs, relative to _shared/ui, in page order. */
function scripts() {
	return [
		'vendor/js-yaml.min.js',
		'vendor/fflate.umd.js',
		'_generated/hotstring_template_registry.js',
		'hotstring_template_text.js',
		'hotstring_template_numbers.js',
		'hotstring_template_dates.js',
		'hotstring_template_results.js',
		'hotstring_template.js',
		'_generated/terminators.js',
		'hotstring_trigger_conflicts.js',
		'_generated/hotstring_import_sources.js',
		...CORE_SCRIPTS,
		...formatScripts(),
		'_generated/hotstring_import_words.js',
		'hotstring_import/plan/advise_texts.js',
		'hotstring_import/plan/advise_triggers.js',
		'hotstring_import/plan/advise_losses.js',
		'hotstring_import/advice.js',
		'_generated/remap_import_catalog.js',
		...REMAP_CORE_SCRIPTS,
		...remapScripts()
	];
}

/**
 * Loads the library.
 * @returns {Object} HOTSTRING_IMPORT with every reader registered.
 */
function load() {
	const context = vm.createContext({ TextDecoder, TextEncoder, atob, btoa, console });
	for (const relative of scripts()) {
		vm.runInContext(fs.readFileSync(path.join(UI, relative), 'utf8'), context, {
			filename: relative
		});
	}
	return vm.runInContext('HOTSTRING_IMPORT', context);
}

/**
 * Loads the library with the remap readers.
 * @returns {{Import: Object, Remap: Object, catalog: Object}} Both modules and the remap rules.
 */
function loadAll() {
	const context = vm.createContext({ TextDecoder, TextEncoder, atob, btoa, console });
	for (const relative of scripts()) {
		vm.runInContext(fs.readFileSync(path.join(UI, relative), 'utf8'), context, {
			filename: relative
		});
	}
	const Remap = vm.runInContext('REMAP_IMPORT', context);
	return {
		Import: vm.runInContext('HOTSTRING_IMPORT', context),
		Remap,
		catalog: Remap.catalogue(vm.runInContext('REMAP_IMPORT_CATALOG', context))
	};
}

/**
 * Reads what the user named into the entries of one source: a file is one
 * entry, a folder is every file below it, hidden ones included (AutoKey keeps
 * its descriptions in .<name>.json), with '/'-separated relative paths.
 * @param {string} target - A file or folder path.
 * @returns {{name: string, entries: Array<{path: string, bytes: Uint8Array}>}} The source parts.
 */
function readEntries(target) {
	const stat = fs.statSync(target);
	const name = path.basename(target);
	if (stat.isFile())
		return { name, entries: [{ path: name, bytes: new Uint8Array(fs.readFileSync(target)) }] };
	const entries = [];
	const walk = (folder, prefix) => {
		for (const entry of fs
			.readdirSync(folder, { withFileTypes: true })
			.sort((a, b) => (a.name < b.name ? -1 : 1))) {
			const absolute = path.join(folder, entry.name);
			const relative = prefix ? `${prefix}/${entry.name}` : entry.name;
			if (entry.isDirectory()) walk(absolute, relative);
			else if (entry.isFile())
				entries.push({ path: relative, bytes: new Uint8Array(fs.readFileSync(absolute)) });
		}
	};
	walk(target, '');
	return { name, entries };
}

module.exports = { load, loadAll, scripts, readEntries, UI };
