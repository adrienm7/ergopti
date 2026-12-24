// tools/test/test-find-order-culprit.cjs

/**
 * ==============================================================================
 * TEST MODULE: Search Of The Earlier Test At Fault
 * DESCRIPTION:
 * The search must name exactly the tests that are needed, keep their order, and
 * take few runs: each one costs seconds of Wine.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { smallestCause } = require('./lib/order-culprit.cjs');
const { parseArguments, processFiles } = require('./find-order-culprit.cjs');
const { BATCH_FILES } = require('./run-ahk-wine-suite.cjs');
const { seeded, shuffled } = require('./lib/stress-plan.cjs');

const EARLIER = Array.from({ length: 654 }, (_, index) => index);

/** Searches a red that needs every one of these, and counts the runs. */
async function search(needed) {
	let runs = 0;
	const found = await smallestCause(EARLIER, async (kept) => {
		runs++;
		assert.deepEqual(
			kept,
			[...kept].sort((a, b) => a - b),
			'the order of the run is kept'
		);
		return needed.every((one) => kept.includes(one));
	});
	return { found, runs };
}

async function main() {
	for (const culprit of [0, 206, 653]) {
		const { found, runs } = await search([culprit]);
		assert.deepEqual(found, [culprit]);
		assert.ok(runs <= 2 * Math.ceil(Math.log2(EARLIER.length)), `${runs} runs for one culprit`);
	}
	assert.deepEqual((await search([12, 640])).found, [12, 640], 'two tests that are both needed');
	assert.deepEqual((await search([3, 4, 500])).found, [3, 4, 500]);
	assert.deepEqual(await smallestCause([7], async () => true), [7]);

	const options = parseArguments([
		'--red=unit/a.ahk - tray: a pause - or a resume',
		'--shuffle=71833'
	]);
	assert.equal(options.file, 'unit/a.ahk');
	assert.equal(options.test, 'tray: a pause - or a resume', 'a name may hold a dash');
	assert.throws(
		() => parseArguments(['--red=a name alone', '--shuffle=1']),
		/as the run printed it/
	);
	assert.throws(() => parseArguments(['--red=unit/a.ahk - x']), /seed/);
	assert.throws(() => parseArguments(['--seed=1']), /unknown/);

	// The same split as the run: the files that shared the process of the red one.
	const files = Array.from({ length: 150 }, (_, index) => `unit/${index}.ahk`);
	const order = shuffled(files, seeded(5));
	const batch = processFiles(files, { seed: 5, file: order[BATCH_FILES + 1] });
	assert.deepEqual(batch, order.slice(BATCH_FILES, 2 * BATCH_FILES));
	assert.throws(
		() => processFiles(files, { seed: 5, file: 'unit/gone.ahk' }),
		/not a file of that run/
	);
	console.log('[OK] the search names the tests that turn one red, in few runs.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
