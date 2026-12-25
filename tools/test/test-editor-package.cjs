// tools/test/test-editor-package.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Package Tests
 * DESCRIPTION:
 * Runs every file of editor-package/, the behavioural tests of the layout
 * editor package sources, each in its own process, and stops at the first
 * failure. It is both the suite check and the command of the mutation run.
 *
 * FEATURES & RATIONALE:
 * 1. One process per file: each loads the package scripts into its own realm
 *    and may replace a page global, which must not reach the next one. It
 *    inherits the environment variable that selects a mutant.
 * 2. Found by name, so a new file cannot be left out; an empty selection fails
 *    rather than reporting success, or letting every mutant survive.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const DIRECTORY = path.join(__dirname, 'editor-package');
const files = fs
	.readdirSync(DIRECTORY)
	.filter((name) => name.endsWith('.cjs'))
	.sort();
assert.ok(files.length > 0, 'no layout editor package test was found');

for (const name of files) {
	const result = spawnSync(process.execPath, [path.join(DIRECTORY, name)], { stdio: 'inherit' });
	assert.equal(result.status, 0, `${name} failed`);
}
console.log(`[OK] layout editor package: ${files.length} test files`);
