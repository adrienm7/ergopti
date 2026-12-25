// tools/test/lib/browser-scenarios.cjs

/**
 * ==============================================================================
 * MODULE: Browser Scenarios
 * DESCRIPTION:
 * Runs the scenarios of a page test over several browsers at once. Each one
 * opens its own page, so their order never mattered; run one after the other,
 * the layout editor's took 14 minutes on one of the runner's four cores.
 *
 * FEATURES & RATIONALE:
 * 1. A browser runs one scenario at a time: the clipboard and the focused
 *    window belong to the browser, not to the page.
 * 2. Every scenario runs, whatever the others do, and the run fails with each
 *    failure under its scenario's name.
 * 3. A scenario that is not a named function, or is listed twice, is refused:
 *    it would be reported as another one.
 * ==============================================================================
 */

'use strict';

const os = require('node:os');

/**
 * Runs every scenario and prints each one's time.
 * @param {Array<(browser: object, origin: string) => Promise<void>>} scenarios
 *   Named asynchronous functions, the longest first.
 * @param {{launch: () => Promise<object>, origin: string, jobs?: number,
 *   log?: (line: string) => void}} options How to open a browser, the address
 *   served, and the number of browsers (one per core).
 * @returns {Promise<number>} The number of scenarios that ran, all of them green.
 */
async function runScenarios(scenarios, { launch, origin, jobs, log = console.log }) {
	const names = scenarios.map((scenario) => scenario.name);
	const refused = names.filter((name, index) => !name || names.indexOf(name) !== index);
	if (names.length === 0 || refused.length > 0)
		throw new Error(`each scenario needs a name of its own: ${refused.join(', ') || 'none given'}`);
	const failures = [];
	const queue = [...scenarios];
	const worker = async () => {
		let browser = await launch();
		try {
			while (queue.length > 0) {
				// One that crashed fails the scenario it ran, not all those after it.
				if (!browser.isConnected()) browser = await launch();
				const scenario = queue.shift();
				const started = Date.now();
				let state = 'ok';
				try {
					await scenario(browser, origin);
				} catch (error) {
					state = 'FAILED';
					failures.push(new Error(`${scenario.name}: ${error?.stack || error}`));
				}
				log(`  ${state} ${scenario.name} (${((Date.now() - started) / 1000).toFixed(1)} s)`);
			}
		} finally {
			await browser.close();
		}
	};
	const browsers = Math.min(jobs ?? os.availableParallelism(), scenarios.length);
	const workers = await Promise.allSettled(Array.from({ length: browsers }, worker));
	for (const { reason } of workers) if (reason) failures.push(reason);
	if (failures.length > 0)
		throw new AggregateError(failures, failures.map((failure) => failure.message).join('\n'));
	return scenarios.length;
}

module.exports = { runScenarios };
