// tools/test/test-analyzer-comparer-behaviour.cjs

/**
 * ==============================================================================
 * MODULE: Behaviour of the Comparer
 * DESCRIPTION:
 * Runs every test of analyzer-comparer/: the Comparer's real page, mounted on
 * the small DOM of lib/comparer-dom.cjs, driven as a reader drives it.
 *
 * FEATURES & RATIONALE:
 * 1. One process a file: each holds one page's global scope.
 * 2. Files run side by side, one a core, and every failure is reported.
 * 3. An empty folder fails: a check that runs nothing proves nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFile } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const FOLDER = path.join(__dirname, 'analyzer-comparer');
// A file that runs longer is stuck: the whole set takes a few seconds a file.
const FILE_TIMEOUT_MS = 180000;

/** Runs one test file; resolves to null, or to what it printed when it failed. */
function run(file) {
	return new Promise((resolve) => {
		execFile(
			process.execPath,
			[path.join(FOLDER, file)],
			{ timeout: FILE_TIMEOUT_MS, maxBuffer: 16 * 1024 * 1024 },
			(error, stdout, stderr) =>
				resolve(error ? `${file}: ${error.message}\n${stdout}${stderr}` : null)
		);
	});
}

async function main() {
	const files = fs.readdirSync(FOLDER).filter((name) => name.endsWith('.test.cjs'));
	assert.ok(files.length > 0, 'analyzer-comparer holds no test');
	const queue = files.slice();
	const failures = [];
	const worker = async () => {
		for (let file = queue.shift(); file; file = queue.shift()) {
			const failure = await run(file);
			if (failure) failures.push(failure);
		}
	};
	await Promise.all(Array.from({ length: os.availableParallelism() }, worker));
	assert.equal(failures.length, 0, failures.join('\n'));
	console.log(`analyzer-comparer behaviour: ${files.length} files pass`);
}

main().catch((error) => {
	console.error(error.message);
	process.exit(1);
});
