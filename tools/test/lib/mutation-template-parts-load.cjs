// tools/test/lib/mutation-template-parts-load.cjs

/**
 * ==============================================================================
 * MODULE: One Classic Page Script In This Realm
 * DESCRIPTION:
 * Evaluates one script of the shared UI as the page does, but in the realm of
 * the test, so its objects compare with assert.deepStrictEqual. The scripts are
 * classic scripts in an ES module package, which require() would read as empty
 * modules.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const { loadTemplatePage } = require('./hotstring-template-scripts.cjs');

/**
 * @param {string} file The script, below _shared/ui/.
 * @param {string} name The global the script declares.
 * @returns {object} What the script publishes, which must also be its export.
 */
function loadScript(file, name) {
	const path = shared('ui', file);
	const source = fs.readFileSync(path, 'utf8');
	const run = vm.runInThisContext(`(function (module) {${source}\nreturn ${name};\n})`, {
		filename: path
	});
	const module_ = { exports: {} };
	const published = run(module_);
	assert.strictEqual(module_.exports, published, `${file} exports ${name} to Node`);
	// A page has no `module`: the script must load without it.
	assert.ok(run(undefined), `${file} publishes ${name} in a page`);
	return published;
}

/** A plain copy of a value made in another realm. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/** The picker model over the page's template engine and its registry. */
function loadPickerModel() {
	const PICKER = loadScript('hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
	const page = loadTemplatePage();
	const registry = plain(page.registry);
	const engine = page.Template.create(page.registry);
	return { PICKER, page, plain, registry, engine, model: PICKER.create(registry, engine) };
}

module.exports = { loadScript, loadPickerModel };
