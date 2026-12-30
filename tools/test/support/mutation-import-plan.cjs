// tools/test/support/mutation-import-plan.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Test Support
 * DESCRIPTION:
 * What the import and remap checks share: the library as a page loads it, a
 * page of its own for the cases that need a script missing or registered
 * twice, and the small values a test builds by hand.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const Loader = require('../../lib/hotstrings/hotstring-import.cjs');
const { requireScripts } = require('./declared_scripts.cjs');

requireScripts(Loader.scripts(), [
	...['readers/files.js', 'readers/html.js', 'plan/names.js'],
	'remap_import/core/settings.js'
]);

const { Import, Remap, catalog } = Loader.loadAll();

/** A value without the prototypes of the library's realm. */
const plain = (value) => (value === undefined ? value : JSON.parse(JSON.stringify(value)));

/** Compares values, not prototypes. */
const same = (actual, expected, message) =>
	assert.deepEqual(plain(actual), plain(expected), message);

/**
 * A page of its own, loading the listed scripts only.
 * @param {function(string): boolean} [keep] - Which scripts of the page to load.
 * @returns {{run: function(string): *, load: function(string): void, context: Object}}
 */
function page(keep = () => true) {
	const context = vm.createContext({ TextDecoder, TextEncoder, atob, btoa, console });
	const load = (relative) =>
		vm.runInContext(fs.readFileSync(path.join(Loader.UI, relative), 'utf8'), context, {
			filename: relative
		});
	Loader.scripts().filter(keep).forEach(load);
	return { context, load, run: (code) => vm.runInContext(code, context) };
}

/** A source of text files: makeSource({ 'name.ext': 'content' }). */
const source = (files) =>
	Import.makeSource(
		Object.keys(files)[0],
		Object.entries(files).map(([name, text]) => ({
			path: name,
			bytes: new Uint8Array(Buffer.from(text))
		}))
	);

const FLAGS = { is_word: true, auto_expand: false, is_case_sensitive: false, final_result: false };

/** One parsed item, plain text unless the extra says otherwise. */
const item = (trigger, output, extra = {}) => ({
	trigger,
	output,
	template: false,
	category: [],
	label: '',
	where: '',
	lookalikes: [],
	...extra,
	flags: { ...FLAGS, ...(extra.flags || {}) }
});

/** The parse result of some items. */
const result = (...items) => ({
	format: 'csv',
	source: 'test.csv',
	skipped: [],
	warnings: [],
	items
});

/** The plan of some items against a model. */
const planOf = (model, ...items) =>
	Import.plan([result(...items)], model, { defaultCategory: 'Imported' });

module.exports = { Import, Remap, catalog, plain, same, page, source, item, result, planOf };
