// tools/mutation/kill-order.cjs

/**
 * ==============================================================================
 * MODULE: Kill Order
 * DESCRIPTION:
 * Which of the tests reaching a mutant runs first.
 *
 * FEATURES & RATIONALE:
 * 1. One red test settles a mutant, so the time of a kill is the time before
 *    that test. The tests that just killed a mutant of the same source, then
 *    those written for it, are the likeliest to kill the next one.
 * 2. The order never drops a test: a mutant still survives only when every test
 *    reaching it passed, so no verdict depends on it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

// The latest killers of a source that run before its own tests.
const REMEMBERED = 8;
// A test named after the source outranks one that only shares its folders.
const NAMED = 100;

const stem = (file) => path.posix.basename(file, path.posix.extname(file)).toLowerCase();

/**
 * How much a test file looks written for a source: the folders of the source it
 * lies under, and its name.
 * @param {string} source Repository-relative path.
 * @param {string} test Repository-relative path.
 * @returns {number} Higher is nearer.
 */
function nearness(source, test) {
	const folders = new Set(path.posix.dirname(test).split('/'));
	const shared = path.posix
		.dirname(source)
		.split('/')
		.filter((folder) => folders.has(folder)).length;
	return shared + (stem(test).includes(stem(source)) ? NAMED : 0);
}

/** The order of the tests of each source, which its kills change. */
class KillOrder {
	constructor() {
		this.killers = new Map();
	}

	/** Notes that a test file killed a mutant of a source. */
	record(source, test) {
		const others = (this.killers.get(source) || []).filter((file) => file !== test);
		this.killers.set(source, [test, ...others].slice(0, REMEMBERED));
	}

	/**
	 * Sorts tests: the latest killers, then the nearest, then the quickest.
	 * @param {string} source The mutated file.
	 * @param {T[]} tests What to sort; it is left as it is.
	 * @param {(test: T) => {file: string, ms: number}} describe A test's file and time.
	 * @returns {T[]} Every one of them.
	 * @template T
	 */
	sort(source, tests, describe) {
		const killers = this.killers.get(source) || [];
		const ranked = tests.map((test) => {
			const { file, ms } = describe(test);
			const turn = killers.indexOf(file);
			return { test, ms, turn: turn === -1 ? killers.length : turn, near: nearness(source, file) };
		});
		return ranked
			.sort((left, right) => left.turn - right.turn || right.near - left.near || left.ms - right.ms)
			.map(({ test }) => test);
	}
}

module.exports = { KillOrder, nearness };
