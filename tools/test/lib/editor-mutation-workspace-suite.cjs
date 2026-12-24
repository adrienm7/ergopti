// tools/test/lib/editor-mutation-workspace-suite.cjs

/**
 * ==============================================================================
 * MODULE: Editor Mutation Test Suite Runner
 * DESCRIPTION:
 * Registers the named cases of one editor test file and runs them in order, the
 * synchronous and the asynchronous ones alike.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/**
 * Makes the case list of one test file.
 * @param {string} label What the success line calls the cases.
 * @param {() => void} [reset] Called before each case.
 * @returns {{test: Function, run: Function}} Registers a case; runs them all.
 */
function createSuite(label, reset = () => {}) {
	const tests = [];
	const test = (name, fn) => tests.push([name, fn]);

	async function runAll() {
		for (const [name, fn] of tests) {
			reset();
			try {
				await fn();
			} catch (error) {
				console.error(`not ok - ${name}`);
				throw error;
			}
		}
		assert.ok(tests.length > 0, 'no case was registered');
		console.log(`ok - ${tests.length} ${label}`);
		process.exitCode = 0;
	}

	const run = () => {
		// A promise that never settles ends node quietly: the run passes only at its end.
		process.exitCode = 1;
		runAll().catch((error) => {
			console.error(error);
			process.exit(1);
		});
	};

	return { test, run };
}

module.exports = { createSuite };
