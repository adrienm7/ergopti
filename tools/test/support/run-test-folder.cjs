// tools/test/support/run-test-folder.cjs

/**
 * ==============================================================================
 * MODULE: Test Folder Runner
 * DESCRIPTION:
 * Runs every *.test.cjs and *.test.mjs file below one folder, each in its own
 * Node process, for the single suite check of a lot.
 *
 * FEATURES & RATIONALE:
 * 1. One suite entry per lot: a new test file needs no shared registry edit.
 * 2. An empty folder fails: a check that runs nothing cannot pass.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFile } = require('node:child_process');

const TEST_FILE = /\.test\.(cjs|mjs)$/;
const OUTPUT_BYTES = 64 * 1024 * 1024;

/** Runs one file and resolves with its verdict. */
function runFile(file) {
	return new Promise((resolve) => {
		execFile(process.execPath, [file], { maxBuffer: OUTPUT_BYTES }, (error, stdout, stderr) =>
			resolve({ file, failed: error !== null, output: stdout + stderr })
		);
	});
}

/**
 * Runs the tests of a folder and sets the exit code.
 * @param {string} folder Absolute path of the folder.
 * @returns {Promise<void>} Settles once every file has ended.
 */
async function runFolder(folder) {
	const files = fs
		.readdirSync(folder, { recursive: true })
		.filter((name) => TEST_FILE.test(name))
		.sort()
		.map((name) => path.join(folder, name));
	if (files.length === 0) throw new Error(`no test below ${folder}`);
	let next = 0;
	const failures = [];
	const worker = async () => {
		while (next < files.length) {
			const result = await runFile(files[next++]);
			if (result.failed) failures.push(result);
		}
	};
	const width = Math.max(1, Math.floor(os.availableParallelism() / 2));
	await Promise.all(Array.from({ length: width }, worker));
	for (const { file, output } of failures) console.error(`FAIL ${path.basename(file)}\n${output}`);
	console.log(`${files.length - failures.length} of ${files.length} test files passed`);
	if (failures.length > 0) process.exitCode = 1;
}

module.exports = { runFolder };
