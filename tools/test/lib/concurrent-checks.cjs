// tools/test/lib/concurrent-checks.cjs

/**
 * ==============================================================================
 * MODULE: Concurrent Checks
 * DESCRIPTION:
 * Names and counts the checks of a test whose long cases each own their
 * fixture and mostly wait, and runs those side by side.
 *
 * FEATURES & RATIONALE:
 * 1. A synchronous body runs at once, in order; an asynchronous one joins the
 *    running ones, at most LIMIT together. A field report scenario spends
 *    nearly all of its 10 to 20 seconds in the collector's own waits.
 * 2. settled() must be awaited: it returns the count only when every check has
 *    ended, and fails with every failure, so no red is lost and no fixture is
 *    removed under a running case.
 * ==============================================================================
 */

'use strict';

// More would compete for the cores with the checks this one runs beside.
const LIMIT = 4;

/**
 * Opens the checks of one test.
 * @param {(line: string) => void} [log] Receives one line per passed check.
 * @returns {{check: (name: string, body: () => void|Promise<void>) => void,
 *   settled: () => Promise<number>}}
 */
function concurrentChecks(log = console.log) {
	let passed = 0;
	let running = 0;
	const failures = [];
	const queue = [];
	const ended = [];
	const pass = (name) => {
		passed += 1;
		log(`PASS ${name}`);
	};
	const next = () => {
		while (running < LIMIT && queue.length > 0) {
			running += 1;
			queue.shift()();
		}
	};
	return {
		check(name, body) {
			if (body.constructor.name !== 'AsyncFunction') {
				body();
				pass(name);
				return;
			}
			ended.push(
				new Promise((resolve) => {
					queue.push(() =>
						body()
							.then(
								() => pass(name),
								(error) => failures.push(new Error(`${name}: ${error?.stack || error}`))
							)
							.finally(() => {
								running -= 1;
								next();
								resolve();
							})
					);
				})
			);
			next();
		},
		async settled() {
			await Promise.all(ended);
			if (failures.length === 1) throw failures[0];
			if (failures.length > 1)
				throw new AggregateError(failures, failures.map((failure) => failure.message).join('\n'));
			return passed;
		}
	};
}

/**
 * Runs a test made of checks, removes its fixtures once every case ended, even
 * when one threw at once, and reports the outcome as the process's own.
 * @param {string} title What the test covers.
 * @param {(check: (name: string, body: () => void|Promise<void>) => void) => Promise<void>} body
 *   Names the checks.
 * @param {() => void} cleanup Removes the fixtures.
 * @returns {Promise<void>}
 */
async function runChecks(title, body, cleanup) {
	const { check, settled } = concurrentChecks();
	try {
		try {
			await body(check);
			console.log(`[OK] ${title} (${await settled()} checks).`);
		} finally {
			await settled().catch(() => {});
			cleanup();
		}
	} catch (error) {
		console.error(error);
		process.exitCode = 1;
	}
}

module.exports = { LIMIT, concurrentChecks, runChecks };
