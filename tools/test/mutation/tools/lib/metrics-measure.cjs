// tools/test/mutation/tools/lib/metrics-measure.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Windows Measure Loader
 * DESCRIPTION:
 * Runs bench/metrics-windows.cjs once over a fake browser, for the tests of what
 * it gives the page and of how it ends.
 * ==============================================================================
 */

'use strict';

const { load, fakeProcess, until } = require('./load.cjs');

/**
 * Runs one measure and waits for it to end.
 * @param {object} t The test, which restores the command line.
 * @param {object} doubles page, execFileSync, globals and the record `seen`.
 * @returns {Promise<object>} `seen`, with closed and errors filled.
 */
async function runMeasure(t, { seen, page, execFileSync, globals = {} }) {
	const context = { newPage: async () => page, close: async () => {} };
	const browser = { newContext: async () => context, close: async () => seen.closed++ };
	const stubs = {
		'node:child_process': { execFileSync },
		playwright: { chromium: { launch: async () => browser } }
	};
	const originalArgv = process.argv;
	// cli-option reads the real command line.
	process.argv = ['node', 'measure', '--runs=0'];
	t.after(() => (process.argv = originalArgv));
	load('bench/metrics-windows.cjs', {
		stubs,
		process: fakeProcess({ argv: process.argv, env: {} }),
		globals: {
			...globals,
			console: { log: () => {}, error: (error) => seen.errors.push(error) }
		}
	});
	await until(() => seen.errors.length > 0 || seen.closed === 1);
	await new Promise((resolve) => setImmediate(resolve));
	return seen;
}

module.exports = { runMeasure };
