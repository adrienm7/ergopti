// tools/test/lib/hotstring-template-scripts.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Page Scripts
 * DESCRIPTION:
 * Loads the template engine of the personal hotstrings editor into a vm context
 * exactly as the page does: the scripts named in hotstring_editor/index.html, in
 * the page's order. A test that loads the engine through here fails when the
 * page forgets a script the engine needs.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { shared } = require('../../lib/paths.cjs');

const SCRIPT_TAG = /<script src="\.\.\/((?:_generated\/)?hotstring_template\w*\.js)"/g;

/** The browser globals the engine uses. */
const PAGE_GLOBALS = { TextEncoder, TextDecoder, btoa, atob };

/** The template scripts of the page, in load order. */
function templateScripts() {
	const page = fs.readFileSync(shared('ui/hotstring_editor/index.html'), 'utf8');
	const names = [...page.matchAll(SCRIPT_TAG)].map((match) => match[1]);
	if (names.length === 0) throw new Error('the editor page loads no template script');
	return names;
}

/**
 * Runs the page's template scripts in a new context.
 * @param {object} [globals] More globals of the context.
 * @returns {{context: object, registry: object, Template: object, Results: object, Picker: object}}
 */
function loadTemplatePage(globals = {}) {
	const context = vm.createContext({ ...PAGE_GLOBALS, ...globals });
	for (const name of templateScripts())
		vm.runInContext(fs.readFileSync(shared('ui', name), 'utf8'), context, {
			filename: path.basename(name)
		});
	const read = (expression) => vm.runInContext(expression, context);
	return {
		context,
		registry: read('HOTSTRING_TEMPLATE_REGISTRY'),
		Template: read('HOTSTRING_TEMPLATE'),
		Results: read('HOTSTRING_TEMPLATE_RESULTS'),
		Picker: read('HOTSTRING_TEMPLATE_PICKER')
	};
}

module.exports = { loadTemplatePage };
