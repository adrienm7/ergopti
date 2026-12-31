// tools/test/support/search-status-page.cjs

/**
 * ==============================================================================
 * MODULE: Search Status in a Fake Page
 * DESCRIPTION:
 * Loads the shared status line (common/ui/search_status.js) into a page a test
 * runs in a realm of its own, with its pause held: a test types, reads that the
 * line has not moved, ends the pause and reads what is said.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { abs } = require('../../lib/repo-paths.cjs');

const SOURCE = abs('lab.ui', 'search_status.js');

/**
 * Loads the script and holds its pauses; every other timer goes where it went.
 * @param {object} context - A created context whose window is itself.
 * @returns {function(): number} Ends the pauses; answers how many there were.
 */
function loadSearchStatus(context) {
	vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
	const others = context.setTimeout;
	const pauses = new Map();
	context.setTimeout = (run, ms) => {
		if (ms !== context.SearchStatus.PAUSE_MS) return others(run, ms);
		const pause = Symbol('pause');
		pauses.set(pause, run);
		return pause;
	};
	context.clearTimeout = (pause) => pauses.delete(pause);
	return () => {
		const ended = [...pauses.values()];
		pauses.clear();
		for (const run of ended) run();
		return ended.length;
	};
}

module.exports = { loadSearchStatus };
