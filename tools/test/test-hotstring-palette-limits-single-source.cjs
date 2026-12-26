// tools/test/test-hotstring-palette-limits-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Limits Single Source
 * DESCRIPTION:
 * The registry (_shared/core/timing/data/constants.toml, [ui]) holds the
 * hotstring palette's limits: how many past searches are kept and the longest
 * timed pause. The drivers read them there; the page script cannot, so this
 * check fails when it types another value, and a pause the page offers is never
 * refused by a host. The mask of a private output is still typed by the shared
 * Lua catalogue and the Windows palette, and compared here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const { loadPaletteSearch } = require('./lib/hotstring-palette-search.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const TOML = loadCjsModule(repoPaths.abs('ergoptia.shared', 'ui', 'vendor', 'smol-toml.js'));
const ROOTS = {
	_shared: repoPaths.abs('ergoptia.shared'),
	windows: repoPaths.abs('ergoptia.windows')
};
/** Reads a source by its driver-tree path (_shared/… or windows/…). */
const read = (relative) => {
	const [tree, ...rest] = relative.split('/');
	return fs.readFileSync(path.join(ROOTS[tree], ...rest), 'utf8');
};

const Search = loadPaletteSearch();
const { ui } = TOML.parse(read('_shared/core/timing/data/constants.toml'));
const page = { history: Search.HISTORY_LIMIT, pause: Search.PAUSE_MAX_MINUTES };

/** The one number an assignment pattern finds in a source, or a failure naming it. */
function value(relative, pattern) {
	const match = read(relative).match(pattern);
	assert.ok(match, `${relative} declares ${pattern}`);
	return match[1];
}

const catalogue = '_shared/hotstrings/engine/catalogue/palette_catalogue.lua';
const ahkPalette = 'windows/hotstrings/ui/hotstring_palette.ahk';

assert.equal(
	page.history,
	ui.hotstring_palette_history_searches,
	'the page keeps another number of past searches'
);
assert.equal(page.pause, ui.timed_pause_max_minutes, 'the page offers a pause of another length');
assert.equal(
	value(catalogue, /^M\.PRIVATE_MASK = "([^"]+)"$/m),
	value(ahkPalette, /^global HSP_PRIVATE_MASK := "([^"]+)"$/m),
	'the private mask'
);
console.log('PASS hotstring palette limits single-sourced on the page, the registry');
