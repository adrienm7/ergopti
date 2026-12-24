// tools/test/test-analyzer-formats-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Behaviour Tests
 * DESCRIPTION:
 * Runs every *.test.cjs of the analyzer-formats folder beside it: what the layout readers,
 * the PDF reader, the corpus list and the analysis page's widgets promise.
 *
 * FEATURES & RATIONALE:
 * 1. Each file exports one function, sync or async, that throws when a promise
 *    breaks; the mutation harness of this lot runs the same files.
 * 2. A folder without any test file fails, so a moved folder cannot pass empty.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');

const DIR = path.join(__dirname, 'analyzer-formats');

/** The test files, those whose name starts with one of the prefixes when given. */
function testFiles(prefixes) {
	return fs
		.readdirSync(DIR)
		.filter((name) => name.endsWith('.test.cjs'))
		.filter((name) => !prefixes || prefixes.some((prefix) => name.startsWith(prefix)))
		.sort()
		.map((name) => path.join(DIR, name));
}

/** Runs the files one after the other; the first broken promise throws. */
async function run(files) {
	for (const file of files) await require(file)();
	return files.length;
}

if (require.main === module) {
	const files = testFiles();
	if (files.length === 0) throw new Error(`no test file in ${DIR}`);
	// A promise a test never sees settle drains the event loop: that is not a pass.
	process.exitCode = 1;
	run(files).then(
		(count) => {
			process.exitCode = 0;
			console.log(`analyzer formats behaviour: ${count} files OK`);
		},
		(error) => {
			console.error(error);
			process.exit(1);
		}
	);
}

module.exports = { testFiles, run };
