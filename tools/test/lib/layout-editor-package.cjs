// tools/test/lib/layout-editor-package.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Package Loader
 * DESCRIPTION:
 * Loads the classic scripts of {editor} from the package itself,
 * in the order the editor page loads them, and returns their globals.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources, not the app mounts: a mutation run changes the package
 *    file, so a test that read the mounted copy would never see the change.
 * 2. This realm, not a fresh vm context: the mutation switch is read from
 *    `process.env`, which a bare context does not have, so every mutant would
 *    survive there. It also keeps assert.deepStrictEqual usable on results.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');

const PACKAGE = repoPaths.abs('editor');
const SRC = path.join(PACKAGE, 'src');

/** Every script a page loads, in its order; 'ui:' marks a shared script outside the package. */
const SCRIPTS = [
	['_generated', 'layer_editor', 'layer_data.js'],
	['_generated', 'layout_composer', 'composer_data.js'],
	['src', 'common', 'layer_editor', 'layer_model.js'],
	['src', 'common', 'layout_composer', 'composer_model.js'],
	['src', 'common', 'layout_composer', 'reference_layouts.js'],
	['src', 'common', 'layout_composer', 'source_model.js'],
	['src', 'common', 'layout_composer', 'source_compiler.js'],
	['src', 'common', 'layout_composer', 'source_emulation.js'],
	['_generated', 'layout_editor', 'key_tables.js'],
	['src', 'common', 'layout_editor', 'zip_writer.js'],
	['src', 'web', 'layout_editor', 'workspace.js'],
	['src', 'common', 'layout_editor', 'toml_prelude.js'],
	['ui:', 'vendor', 'smol-toml.js'],
	['src', 'common', 'layout_composer', 'target_compiler.js'],
	['_generated', 'layout_editor', 'kbd_dll_writer.js'],
	['_generated', 'layout_editor', 'kbd_setup_stub.js'],
	['src', 'common', 'layout_editor', 'source_io.js'],
	['ui:', 'edit_history.js'],
	['src', 'common', 'layout_editor', 'editor_model.js']
];

/**
 * Absolute path of one script.
 * @param {string|string[]} entry A SCRIPTS entry, or its package-relative path with '/'.
 */
function scriptPath(entry) {
	const parts = Array.isArray(entry) ? entry : entry.replace(/^ui:/, 'ui:/').split('/');
	return parts[0] === 'ui:' ? shared('ui', ...parts.slice(1)) : path.join(PACKAGE, ...parts);
}

/** Runs one classic script in this realm, so its top-level names become globals. */
function runScript(file) {
	vm.runInThisContext(fs.readFileSync(file, 'utf8'), { filename: file });
}

let loaded = null;

/**
 * Loads the whole page script list once and returns the globals by name.
 * A top-level const is not a property of globalThis, hence the expression.
 */
function loadEditorPackage() {
	if (loaded) return loaded;
	for (const entry of SCRIPTS) runScript(scriptPath(entry));
	loaded = vm.runInThisContext(
		'({ IO: LayoutSourceIO, M: LayoutEditorModel, Zip: LayoutZipWriter, W: LayoutEditorWorkspace, ' +
			'LayerModel, LayoutComposer, DATA: LAYER_EDITOR_DATA, COMPOSER: LAYOUT_COMPOSER_DATA, ' +
			'STUB: LayoutKbdSetupStub })'
	);
	return loaded;
}

module.exports = { PACKAGE, SRC, SCRIPTS, scriptPath, runScript, loadEditorPackage };
