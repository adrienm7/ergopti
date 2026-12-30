// tools/test/outside_lots/support/page_scripts.cjs

/**
 * ==============================================================================
 * MODULE: Page Script Loader
 * DESCRIPTION:
 * Evaluates scripts of the shared windows without a page, and gives back what
 * they define, by name.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');

/** A value of the page as one of this process, so that two of them compare. */
const plain = (value) => JSON.parse(JSON.stringify(value));

/**
 * Loads scripts of common/ui, in order, in one context.
 * @param {string[]} files Below common/ui, or whole paths.
 * @param {object} [globals] What the scripts find defined.
 * @returns {(name: string) => any} Reads one of their names.
 */
function pageScripts(files, globals = {}) {
	const sandbox = { console, ...globals };
	sandbox.window ??= sandbox;
	const context = vm.createContext(sandbox);
	for (const file of files) {
		const filename = path.isAbsolute(file) ? file : shared('ui', ...file.split('/'));
		vm.runInContext(fs.readFileSync(filename, 'utf8'), context, { filename });
	}
	return (name) => vm.runInContext(name, context);
}

module.exports = { pageScripts, plain };
