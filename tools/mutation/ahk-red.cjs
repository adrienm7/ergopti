// tools/mutation/ahk-red.cjs

/**
 * ==============================================================================
 * MODULE: Red Test Files
 * DESCRIPTION:
 * Keeps which chosen tests fail without any mutant and says it at the end of the
 * lane: they judge nothing, so the mutants only they could kill look like holes
 * of the tests.
 * ==============================================================================
 */

'use strict';

const QUOTED_TESTS = 3;

class RedTests {
	constructor() {
		this.files = new Map();
	}

	/**
	 * Notes a test that fails without any mutant.
	 * @param {string} file Its test file.
	 * @param {string} test Its name.
	 * @param {number} total How many tests the file holds, this one included.
	 */
	note(file, test, total) {
		if (!this.files.has(file)) this.files.set(file, { names: new Set(), total });
		this.files.get(file).names.add(test);
	}

	/** The lines of the lane's report, none while every chosen test is green. */
	lines() {
		if (this.files.size === 0) return [];
		const told = [...this.files].map(([file, { names, total }]) => {
			const share = names.size < total ? `${names.size} of ${total}` : `all ${total}`;
			const some = [...names].slice(0, QUOTED_TESTS).map((name) => `« ${name} »`);
			const more = names.size > QUOTED_TESTS ? ', …' : '';
			return `    ${file}: ${share} test(s) red: ${some.join(', ')}${more}`;
		});
		return [
			`  windows: ${told.length} chosen test file(s) fail without any mutant. What only their red ` +
				'tests could kill shows as survived, uncovered or not judged: make them pass, then run again.',
			...told
		];
	}
}

module.exports = { RedTests };
