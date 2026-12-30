// tools/test/find-order-culprit.cjs

/**
 * ==============================================================================
 * MODULE: Which Earlier Test Turns A Windows Test Red
 * DESCRIPTION:
 * A test red in one order only answers for what another one left. Given the red
 * and its seed, this replays its process under Wine, then runs smaller and
 * smaller sets of the tests before it, in the same order, and prints the ones
 * that are enough to turn it red. One in 654 took six minutes.
 *
 * USAGE:
 *   node find-order-culprit.cjs --red="<file> - <test>" --shuffle=<seed> [--files=<list>]
 *   node find-order-culprit.cjs --red="<file> - <test>" [--shuffle=<seed>] --process=<file>,<file>…
 * --red is the line a run prints after « not ok », or its beginning.
 * --files is the list the run was given; without it, the run was --all.
 * --process is what a red run prints: the files that shared the process, whose tests
 * ran in the order of the registry when no seed is given.
 * Exit: 0 found, 1 the test is not red there, 2 usage or host error.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const wine = require('./lib/wine-host.cjs');
const { smallestCause } = require('./lib/order-culprit.cjs');
const { batchesOf } = require('./lib/wine-batches.cjs');
const { seeded, shuffled } = require('./lib/stress-plan.cjs');
const { BATCH_FILES, LISTED, allFiles, runFiles } = require('./run-ahk-wine-suite.cjs');

// The search ends by itself; this only bounds a run that hangs.
const RUN_LIMIT_MS = 1800000;
const RED = new Set(['fail', 'abort']);

function parseArguments(argv) {
	const options = {};
	for (const argument of argv) {
		const [, name, value] = argument.match(/^--(red|shuffle|files|process)=(.+)$/s) || [];
		if (!name) throw new Error(`unknown or incomplete option ${argument}`);
		options[name] = value;
	}
	const [file, ...test] = (options.red || '').split(' - ');
	if (!/\.ahk$/.test(file) || test.length === 0)
		throw new Error('--red needs "<file> - <test>", as the run printed it');
	const together = options.process?.split(',');
	if (!/^[1-9]\d*$/.test(options.shuffle ?? (together ? '1' : '')))
		throw new Error('--shuffle needs the seed of the run');
	const seed = options.shuffle && Number(options.shuffle);
	return { ...options, file, test: test.join(' - '), seed, process: together };
}

/**
 * The files that shared the red test's process.
 * @param {string[]} files The files of the run, in registry order.
 * @param {{seed: number, file: string, process?: string[]}} options
 * @returns {string[]}
 */
function processFiles(files, { seed, file, process: together }) {
	if (together) return together;
	const order = shuffled(files, seeded(seed));
	const batch = batchesOf(order, BATCH_FILES).find((files) => files.includes(file));
	if (!batch) throw new Error(`${file} is not a file of that run`);
	return batch;
}

async function main(argv) {
	const options = parseArguments(argv);
	const driver = repoPaths.abs('ergoptia.windows');
	const listed = options.files
		? fs.readFileSync(options.files, 'utf8').split(/\r?\n/).filter(Boolean)
		: allFiles(driver);
	const files = processFiles(listed, options);
	const session = wine.openSession(1);
	try {
		const run = async (only, order) =>
			(
				await runFiles(
					...[session, session.desktops[0], path.join(driver, 'tests'), files, only],
					...[Date.now() + RUN_LIMIT_MS, order]
				)
			).tests;
		console.log(`Replaying the ${files.length} files of that process…`);
		const tests = await run(null, options.seed);
		const at = tests.findIndex(
			({ file, test }) => file === options.file && test.startsWith(options.test)
		);
		if (at < 0 || !RED.has(tests[at].status)) {
			console.log('The test is not red there: check the seed, the list and the checkout.');
			return 1;
		}
		const red = tests[at];
		const isRed = async (kept) => RED.has((await run([...kept, red], LISTED)).at(-1)?.status);
		if (await isRed([])) {
			console.log('The test is red alone: no other test is at fault.');
			return 0;
		}
		const cause = await smallestCause(tests.slice(0, at), isRed, (count) =>
			console.log(`  still red after ${count} of the ${at} tests before it`)
		);
		console.log(`Red after ${cause.length === 1 ? 'this test' : 'these tests, all needed'}:`);
		for (const { file, test } of cause) console.log(`  ${file} - ${test}`);
		return 0;
	} finally {
		session.dispose();
	}
}

module.exports = { parseArguments, processFiles };

if (require.main === module)
	main(process.argv.slice(2)).then(
		(code) => process.exit(code),
		(error) => {
			console.error(`find-order-culprit: ${error.message}`);
			process.exit(2);
		}
	);
