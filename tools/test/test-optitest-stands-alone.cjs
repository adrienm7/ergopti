// tools/test/test-optitest-stands-alone.cjs

/**
 * ==============================================================================
 * TEST MODULE: The Check Runner Stands Alone
 * DESCRIPTION:
 * The check runner will leave for a repository of its own. Copied to an empty folder it
 * passes its own tests, and no source of it names this product.
 *
 * FEATURES & RATIONALE:
 * 1. The copy is the proof: a file read outside the folder is missing there, however
 *    its path was written.
 * 2. The license keeps the author's name, so it is left out of the search.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('#paths');

const TOOL = repoPaths.abs('tools', 'optitest');
// The product, its drivers and its runner: what a configuration tells the engine.
const OURS = /ergopti|autohotkey|\bahk\b|hammerspoon|verify-change/i;

/** The lines of a text that name this repository's own things. */
const naming = (text) => text.split('\n').filter((line) => OURS.test(line));

assert.deepEqual(naming('one\nan Ergopti path\nrun.ahk'), ['an Ergopti path', 'run.ahk']);
const files = fs
	.readdirSync(TOOL, { recursive: true, withFileTypes: true })
	.filter((entry) => entry.isFile() && entry.name !== 'LICENSE')
	.map((entry) => path.join(entry.parentPath, entry.name));
assert.ok(files.length > 0, 'the check runner has files');
for (const file of files)
	assert.deepEqual(naming(fs.readFileSync(file, 'utf8')), [], path.relative(TOOL, file));

const work = fs.mkdtempSync(path.join(os.tmpdir(), 'stands-alone-'));
try {
	const copy = path.join(work, 'tool');
	fs.cpSync(TOOL, copy, { recursive: true });
	const tests = fs
		.readdirSync(path.join(copy, 'tests'))
		.filter((name) => /\.test\.cjs$/.test(name));
	assert.ok(tests.length > 0, 'the check runner has tests');
	// A run inside another Node test run would report to it and print nothing.
	const { NODE_TEST_CONTEXT: _context, ...environment } = process.env;
	const run = spawnSync(process.execPath, ['--test', ...tests.map((name) => `tests/${name}`)], {
		cwd: copy,
		env: environment,
		encoding: 'utf8'
	});
	assert.equal(run.status, 0, `${run.stdout}${run.stderr}`);
	console.log(`[OK] ${tests.length} test files of the check runner pass outside the repository.`);
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
