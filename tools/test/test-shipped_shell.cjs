// tools/test/test-shipped_shell.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Shell Scripts
 * DESCRIPTION:
 * Runs the tests of {tools.test}/shipped_shell: what each shell script a user
 * runs, or the application runs for them, does in a small world of its own, and
 * what it refuses. Nothing they run can reach the machine.
 *
 * USAGE: node test-shipped_shell.cjs [--script=<first word of the files>]
 *        npm run test:shipped_shell     every script
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');

const FOLDER = path.join(__dirname, 'shipped_shell');
const OPTION = '--script=';
const scriptOf = (file) => file.split('_')[0];

const files = fs
	.readdirSync(FOLDER)
	.filter((name) => name.endsWith('.test.cjs'))
	.sort();
const [asked, ...more] = process.argv.slice(2);
assert.ok(more.length === 0 && (!asked || asked.startsWith(OPTION)), `unknown argument ${asked}`);

// A new file whose script no check of the suite names would never run in CI.
const registered = loadInventory(REPO_ROOT)
	.checks.filter(({ args }) => args[0] === rel('tools.test', path.basename(__filename)))
	.map(({ args }) => args[1]);
const scripts = [...new Set(files.map(scriptOf))].map((name) => `${OPTION}${name}`);
assert.deepEqual([...registered].sort(), scripts.sort(), 'the suite runs each script once');

const chosen = files.filter((file) => !asked || scriptOf(file) === asked.slice(OPTION.length));
assert.ok(chosen.length > 0, `no test for ${asked}`);
const run = spawnSync(
	process.execPath,
	['--test', '--test-reporter=spec', ...chosen.map((name) => path.join(FOLDER, name))],
	{ stdio: 'inherit' }
);
process.exit(run.status ?? 1);
