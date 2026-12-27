// tools/test/test-hotstrings-web-catalogue.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Catalogue Web Adapter Tests
 * DESCRIPTION:
 * Runs the node:test files of @ergopti/hotstrings/web: the shipped projection,
 * the adapter a browser reads it through and the drivers' output grammar.
 *
 * ROOT CAUSE ENCODED:
 * These files existed behind an npm script no suite ran, so the site could ship
 * a catalogue adapter that typed something else than the drivers type.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, abs } = require('../lib/repo-paths.cjs');

const FOLDER = abs('hotstrings', 'tests', 'web', 'unit');
const TESTS = [
	'adapter.test.js',
	'catalog_package.test.js',
	'catalogue.test.js',
	'output_tokens.test.js',
	'parity.test.js'
];

// A test file added to the folder and not listed here would never run.
assert.deepEqual(
	fs
		.readdirSync(FOLDER)
		.filter((name) => name.endsWith('.test.js'))
		.sort(),
	TESTS,
	'the listed tests are the ones of the folder'
);

const run = spawnSync(
	process.execPath,
	['--test', ...TESTS.map((name) => path.join(FOLDER, name))],
	{ cwd: REPO_ROOT, stdio: 'inherit' }
);
if (run.error) throw run.error;
process.exit(run.status === 0 ? 0 : 1);
