// tools/test/test-web-layout-editor-mutation.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Pages Behavior Runner
 * DESCRIPTION:
 * Starts every behavior test of the layout editor, keyboard map, layout trial
 * and home row pages, kept in web-layout-editor-mutation/.
 *
 * FEATURES & RATIONALE:
 * 1. One registered check for the folder, so a new test file needs no entry.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');

const DIRECTORY = path.join(__dirname, 'web-layout-editor-mutation');
const files = fs
	.readdirSync(DIRECTORY)
	.filter((name) => name.endsWith('.cjs'))
	.sort()
	.map((name) => path.join(DIRECTORY, name));
assert.ok(files.length > 0, 'no layout editor page test was found');

const result = spawnSync(process.execPath, ['--test', ...files], { stdio: 'inherit' });
assert.equal(result.status, 0, 'a layout editor page test failed');
console.log(`[OK] layout editor pages: ${files.length} test files`);
