// tools/test/analyzer-formats/load.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Script Loader
 * DESCRIPTION:
 * Loads one of the layout analysis page scripts in this realm, so a test can
 * call it and compare its values with assert.deepStrictEqual.
 *
 * FEATURES & RATIONALE:
 * 1. The pages load these files as classic scripts publishing a top-level var;
 *    each load wraps the text in a function whose parameters are the page's
 *    globals, so nothing leaks from one test to the next.
 * 2. This realm, not a vm context: a mutation run reads the active mutant from
 *    `process`, which a bare context does not have.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

/**
 * The absolute path of a layout analysis script.
 * @param {string} name - Its path below layout_analysis, e.g. 'board/board_image.js'.
 * @returns {string}
 */
function scriptPath(name) {
	return shared('ui', 'layout_analysis', ...name.split('/'));
}

/**
 * Runs a page script and returns what it publishes.
 * @param {string} name - Its path below layout_analysis.
 * @param {string|null} publishes - The top-level var to return; null returns nothing.
 * @param {object} [globals] - The page's globals, by name. `window` defaults to
 *   an object holding them all, as a page's window does.
 * @returns {*}
 */
function load(name, publishes, globals = {}) {
	const file = scriptPath(name);
	const scope = { ...globals };
	if (!('window' in scope)) scope.window = { ...globals };
	const keys = Object.keys(scope);
	const tail = publishes ? `\nreturn ${publishes};` : '';
	const factory = vm.runInThisContext(
		`(function (${keys.join(', ')}) {${fs.readFileSync(file, 'utf8')}${tail}\n})`,
		{ filename: file }
	);
	return factory(...keys.map((key) => scope[key]));
}

module.exports = { load, scriptPath };
