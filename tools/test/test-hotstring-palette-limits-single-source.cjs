// tools/test/test-hotstring-palette-limits-single-source.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Limits Single Source
 * DESCRIPTION:
 * The hotstring palette's limits are typed in three languages because the page,
 * the shared Lua session and the AutoHotkey port each check them: how many past
 * searches are kept, the bounds of a timed pause and the mask of a private
 * output. The page (search.js) is the source; this check fails when the Lua
 * session and timed pause (_shared) or the Windows palette and timed pause
 * hold another value, so a pause the page offers is never refused by a host.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const toml = require('smol-toml');

const repoPaths = require('../lib/repo-paths.cjs');
const ROOTS = {
	_shared: repoPaths.abs('ergoptia.shared'),
	windows: repoPaths.abs('ergoptia.windows')
};
/** Reads a source by its driver-tree path (_shared/… or windows/…). */
const read = (relative) => {
	const [tree, ...rest] = relative.split('/');
	return fs.readFileSync(path.join(ROOTS[tree], ...rest), 'utf8');
};

const context = vm.createContext({});
vm.runInContext(
	read('_shared/ui/hotstring_palette/search.js') + '\nthis.Search = HotstringPaletteSearch;',
	context
);
const page = { history: context.Search.HISTORY_LIMIT, pause: context.Search.PAUSE_MAX_MINUTES };

/** The one number an assignment pattern finds in a source, or a failure naming it. */
function value(relative, pattern) {
	const match = read(relative).match(pattern);
	assert.ok(match, `${relative} declares ${pattern}`);
	return match[1];
}

// Windows reads its limits from the registry; the page cannot, so both are compared.
const registry = toml.parse(read('_shared/core/timing/data/constants.toml')).ui;
const session = '_shared/hotstrings/engine/catalogue/palette_session.lua';
const catalogue = '_shared/hotstrings/engine/catalogue/palette_catalogue.lua';
const timed = '_shared/shortcuts/engine/timed_pause.lua';
const ahkPalette = 'windows/hotstrings/ui/hotstring_palette.ahk';
const ahkTimed = 'windows/shortcuts/engine/timed_pause.ahk';

assert.equal(
	Number(value(session, /^M\.HISTORY_LIMIT = (\d+)$/m)),
	page.history,
	'Lua session history'
);
assert.equal(registry.hotstring_palette_history_entries, page.history, 'registry history');
value(ahkPalette, /TimingsGet\("ui", "(hotstring_palette_history_entries)"\)/);
assert.equal(
	Number(value(session, /^M\.HISTORY_ENTRY_MAX_BYTES = (\d+)$/m)),
	registry.hotstring_palette_search_characters,
	'the longest past search'
);
value(ahkPalette, /TimingsGet\("ui", "(hotstring_palette_search_characters)"\)/);
assert.equal(
	Number(value(session, /^M\.PAUSE_MAX_MINUTES = (\d+)$/m)),
	page.pause,
	'Lua session pause'
);
assert.equal(Number(value(timed, /^M\.MAX_MINUTES = (\d+)$/m)), page.pause, 'Lua timed pause');
assert.equal(registry.timed_pause_max_minutes, page.pause, 'registry pause');
assert.equal(
	Number(value(timed, /^M\.MIN_MINUTES = (\d+)$/m)),
	registry.timed_pause_min_minutes,
	'the shortest pause'
);
value(ahkTimed, /TimingsGet\("ui", "(timed_pause_min_minutes)"\)/);
value(ahkTimed, /TimingsGet\("ui", "(timed_pause_max_minutes)"\)/);
assert.equal(
	value(catalogue, /^M\.PRIVATE_MASK = "([^"]+)"$/m),
	value(ahkPalette, /^global HSP_PRIVATE_MASK := "([^"]+)"$/m),
	'the private mask'
);
console.log('PASS hotstring palette limits single-sourced on the page, the Lua hosts and Windows');
