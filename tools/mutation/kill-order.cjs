// tools/mutation/kill-order.cjs

/**
 * ==============================================================================
 * MODULE: Kill Order
 * DESCRIPTION:
 * Which of the tests reaching a mutant runs first.
 *
 * FEATURES & RATIONALE:
 * 1. One red test settles a mutant, so the time of a kill is the time before
 *    that test. The tests that killed a mutant of the nearest lines of the same
 *    source, the latest first, then those written for it, are the likeliest to
 *    kill the next one. A lane that names no line gets the latest killers.
 * 2. The order never drops a test: a mutant still survives only when every test
 *    reaching it passed, so no verdict depends on it.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');

// The killers of a source that run before its own tests.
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

	/** Notes that a test file killed a mutant of a line of a source. */
	record(source, test, line = 0) {
		const others = (this.killers.get(source) || []).filter(
			(kill) => kill.test !== test || kill.line !== line
		);
		this.killers.set(source, [{ test, line }, ...others]);
	}

	/** The killers of the lines nearest to one, the latest first among equals. */
	killersNear(source, line) {
		const far = (kill) => Math.abs(kill.line - line);
		const near = [...(this.killers.get(source) || [])].sort(
			(left, right) => far(left) - far(right)
		);
		return [...new Set(near.map(({ test }) => test))].slice(0, REMEMBERED);
	}

	/**
	 * Sorts tests: the killers of the nearest lines, then the nearest tests, then the quickest.
	 * @param {string} source The mutated file.
	 * @param {T[]} tests What to sort; it is left as it is.
	 * @param {(test: T) => {file: string, ms: number}} describe A test's file and time.
	 * @param {number} [line] The mutated line, when the lane knows it.
	 * @returns {T[]} Every one of them.
	 * @template T
	 */
	sort(source, tests, describe, line = 0) {
		const killers = this.killersNear(source, line);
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
