// tools/test/ui-pages/support/mutation-suite.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Test Suite Runner
 * DESCRIPTION:
 * Collects the synchronous cases of one mutation test file, runs them all and
 * exits non-zero when one failed.
 * ==============================================================================
 */

'use strict';

/**
 * @param {string} label The file name printed with the verdict.
 * @returns {{test: Function, run: Function}}
 */
function createSuite(label) {
	const tests = [];
	return {
		test: (name, fn) => tests.push([name, fn]),
		run() {
			let failed = 0;
			for (const [name, fn] of tests) {
				try {
					fn();
					console.log(`ok - ${name}`);
				} catch (error) {
					failed += 1;
					console.error(`not ok - ${name}\n${error.stack}`);
				}
			}
			if (failed) {
				console.error(`FAIL ${label} (${failed} of ${tests.length})`);
				process.exit(1);
			}
			console.log(`PASS ${label} (${tests.length} tests)`);
		}
	};
}

module.exports = { createSuite };
