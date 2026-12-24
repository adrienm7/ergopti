// tools/test/test-browser-scenarios.cjs

/**
 * ==============================================================================
 * TEST MODULE: Browser Scenarios
 * DESCRIPTION:
 * Holds the concurrent runner of the page tests to what the serial walk gave:
 * every scenario runs once, alone in its browser, and none of the failures is
 * lost, a browser that does not start included.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { runScenarios } = require('./lib/browser-scenarios.cjs');

const ORIGIN = 'http://127.0.0.1:1';
const pause = () => new Promise((resolve) => setTimeout(resolve, 5));

/** Browsers that count what runs in them, and scenarios that report to them. */
function fixture(count, failing = [], crashing = []) {
	const browsers = [];
	const ran = [];
	const launch = async () => {
		const browser = { busy: 0, closed: false, crashed: false };
		browser.close = async () => (browser.closed = true);
		browser.isConnected = () => !browser.crashed;
		browsers.push(browser);
		return browser;
	};
	const scenarios = Array.from({ length: count }, (_, index) => {
		const scenario = async (browser, origin) => {
			assert.equal(origin, ORIGIN);
			assert.ok(!browser.crashed, 'nothing runs in a browser that crashed');
			assert.equal(++browser.busy, 1, 'a browser runs one scenario at a time');
			await pause();
			browser.busy--;
			ran.push(index);
			browser.crashed = crashing.includes(index);
			if (failing.includes(index)) throw new Error(`fault ${index}`);
		};
		return Object.defineProperty(scenario, 'name', { value: `scenario${index}` });
	});
	return { browsers, ran, launch, scenarios };
}

const sorted = (list) => [...list].sort((a, b) => a - b);

async function main() {
	const healthy = fixture(12);
	const options = { origin: ORIGIN, jobs: 3, log: () => {} };
	assert.equal(
		await runScenarios(healthy.scenarios, { ...options, launch: healthy.launch }),
		12,
		'every scenario is counted'
	);
	assert.deepEqual(
		sorted(healthy.ran),
		Array.from({ length: 12 }, (_, index) => index)
	);
	assert.equal(healthy.browsers.length, 3);
	assert.ok(healthy.browsers.every((browser) => browser.closed));

	// Two faults, the first and the last scenario: both are named, all ran.
	const lines = [];
	const faulty = fixture(12, [0, 11]);
	await assert.rejects(
		runScenarios(faulty.scenarios, {
			...options,
			launch: faulty.launch,
			log: (line) => lines.push(line)
		}),
		(error) => /scenario0: [^]*fault 0[^]*scenario11: [^]*fault 11/.test(error.message)
	);
	assert.equal(faulty.ran.length, 12, 'a fault stops no other scenario');
	assert.equal(lines.filter((line) => line.includes('FAILED')).length, 2);
	assert.ok(faulty.browsers.every((browser) => browser.closed));

	// A browser that crashes fails its own scenario; another one takes those after it.
	const crashed = fixture(6, [1], [1]);
	await assert.rejects(
		runScenarios(crashed.scenarios, { ...options, jobs: 1, launch: crashed.launch }),
		(error) => error.errors.length === 1 && /scenario1: [^]*fault 1/.test(error.message)
	);
	assert.equal(crashed.ran.length, 6);
	assert.equal(crashed.browsers.length, 2);

	// One browser that does not start is a red, even when the others did the work.
	const partial = fixture(6);
	let launches = 0;
	await assert.rejects(
		runScenarios(partial.scenarios, {
			...options,
			launch: async () => {
				if (++launches === 2) throw new Error('no browser');
				return partial.launch();
			}
		}),
		/no browser/
	);

	// Nothing to run, an unnamed scenario and a repeated one prove nothing.
	const { scenarios, launch } = fixture(2);
	for (const list of [[], [...scenarios, async () => {}], [...scenarios, scenarios[0]]])
		await assert.rejects(runScenarios(list, { ...options, launch }), /needs a name of its own/);
	console.log('[OK] browser scenarios all run, one per browser, and every fault is reported.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
