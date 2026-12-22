// tools/test/lib/hotstring-palette-search.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Search Loader
 * DESCRIPTION:
 * Loads the search of the hotstring palette into a vm context as its page
 * does: the scripts index.html declares up to search.js, in its order.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const repoPaths = require('../../lib/repo-paths.cjs');

const PAGE = repoPaths.abs('ergoptia.shared', 'ui', 'hotstring_palette');

/**
 * Loads the search.
 * @returns {object} HotstringPaletteSearch, as the page sees it.
 */
function loadPaletteSearch() {
	const html = fs.readFileSync(path.join(PAGE, 'index.html'), 'utf8');
	const scripts = [...html.matchAll(/<script src="(search(?:\/\w+)?\.js)"/g)].map((m) => m[1]);
	const context = vm.createContext({});
	for (const file of scripts)
		vm.runInContext(fs.readFileSync(path.join(PAGE, file), 'utf8'), context, { filename: file });
	return vm.runInContext('HotstringPaletteSearch', context);
}

module.exports = { loadPaletteSearch };
