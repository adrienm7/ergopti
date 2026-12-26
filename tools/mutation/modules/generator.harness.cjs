// tools/mutation/modules/generator.harness.cjs

/**
 * ==============================================================================
 * MODULE: Layout Generator Mutation Harness
 * DESCRIPTION:
 * Runs every unit test of @ergopti/generator in this one process and
 * stops at the first failure: Stryker starts it once per mutant. A run cut short
 * fails too. An argument, the mutated file's name, puts the tests named after
 * that file first.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { run } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');

// Below the repository root, or Stryker's copy of it.
const TESTS = repoPaths.abs('generator', 'tests', 'common', 'unit');
// The test files whose name does not start with the source's own.
const TEST_PREFIX = Object.freeze({
	'index.js': 'entry',
	'windows-keyboard-layout.cjs': 'klc-'
});

const source = process.argv[2] || '';
const prefix = TEST_PREFIX[source] || path.parse(source).name;
const names = fs.readdirSync(TESTS).filter((name) => name.endsWith('.test.cjs'));
if (names.length === 0) throw new Error(`no test in ${TESTS}`);
const own = (name) => (prefix !== '' && name.startsWith(prefix) ? 0 : 1);
const files = names
	.sort((a, b) => own(a) - own(b) || a.localeCompare(b))
	.map((name) => path.join(TESTS, name));

let passed = 0;
let complete = false;
// A mutant can end the process before the run does: that is no surviving mutant.
process.on('exit', () => {
	if (!complete) process.exitCode = 1;
});
run({ files, isolation: 'none', concurrency: false })
	.on('test:fail', (event) => {
		console.error(`${event.name}: ${event.details.error.message}`);
		process.exit(1);
	})
	.on('test:pass', () => {
		passed++;
	})
	.on('end', () => {
		// A run that loaded no test must not read as a surviving mutant.
		if (passed === 0) throw new Error('the harness ran no test');
		complete = true;
	})
	.resume();
