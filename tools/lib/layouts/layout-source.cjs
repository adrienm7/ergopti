// tools/lib/layouts/layout-source.cjs

/**
 * ==============================================================================
 * MODULE: Ergopti Layout Source Loader
 * DESCRIPTION:
 * Binds @ergopti/format to this repository: reads the browser model's scripts
 * (_shared/ui/layout_composer), the page's vendored TOML codec and the physical
 * key tables from their owners, and hands them to the package, which builds the
 * source API. The CLI and tests use the same contract a shared editor can load.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../repo-paths.cjs');
const { shared } = require('../paths.cjs');
const { MODEL_SCRIPTS, createLayoutSource } = require(
	repoPaths.abs('format', 'src', 'common', 'index.js')
);

/**
 * Reads a script for the vm, keeping its path for stack traces.
 * @param {string} filename Absolute path.
 * @returns {{filename: string, text: string}} The script.
 */
function script(filename) {
	return { filename, text: fs.readFileSync(filename, 'utf8') };
}

/**
 * Reads a JSON table.
 * @param {string} filename Absolute path.
 * @returns {object} The parsed table.
 */
function table(filename) {
	return JSON.parse(fs.readFileSync(filename, 'utf8'));
}

/** Load the pure source model in the same classic-script order as a page. */
function loadLayoutSource() {
	// The page's own vendored codec (smol-toml's CommonJS build, byte for byte):
	// one TOML reader for the editor and the tools, and none from node_modules, so
	// a CI job without `npm ci` (the Linux E2E rows) can build an install payload.
	return createLayoutSource({
		scripts: MODEL_SCRIPTS.map((name) => script(path.join(shared('ui', 'layout_composer'), name))),
		codec: script(shared('ui', 'vendor', 'smol-toml.js')),
		tables: {
			macKeycodes: table(shared('layouts', 'data', 'mac_keycodes.json')),
			physicalKeys: table(shared('layouts', 'data', 'keycodes', 'physical_keys.json')),
			hidUsages: table(shared('layouts', 'data', 'keycodes', 'hid_usages.json'))
		}
	});
}

module.exports = { loadLayoutSource };
