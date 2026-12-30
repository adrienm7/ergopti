// tools/test/test-hotstrings-web-package.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Package Gate
 * DESCRIPTION:
 * Installs what @ergopti/hotstrings/web locks and runs its own tests, which refuse
 * a source with a line, a branch or a function that none of them executes.
 *
 * ROOT CAUSE ENCODED:
 * The package has a lock file of its own, so no check of the repository started
 * its 800 tests or read its thresholds: both could break and nothing said so.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const { status, error } = spawnSync('npm', ['run', '--silent', 'test:hotstrings-web'], {
	cwd: REPO_ROOT,
	stdio: 'inherit',
	// A color the terminal asks for would hide the figures from a log.
	env: { ...process.env, NO_COLOR: '1' }
});
assert.ifError(error);
assert.equal(status, 0, 'the tests of the hotstring editor package fail');
