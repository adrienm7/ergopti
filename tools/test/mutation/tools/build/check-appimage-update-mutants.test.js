// tools/test/mutation/tools/build/check-appimage-update-mutants.test.js

/**
 * ==============================================================================
 * MODULE: AppImage Update Check Command Behavior Tests
 * DESCRIPTION:
 * check-appimage-update.cjs started as the release lane and the packager start
 * it, in a process of its own: each print option answers with its own value and
 * a call without both files is refused.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import harness from './lib/linux-release-harness.cjs';

const require = createRequire(import.meta.url);
const SCRIPT = path.join(harness.BUILD, 'linux/appimage/check-appimage-update.cjs');
const { APPIMAGE_ASSET, UPDATE_INFORMATION } = require(SCRIPT);

/** What the command answers to these arguments. */
function run(...argv) {
	const { status, stdout, stderr } = spawnSync(process.execPath, [SCRIPT, ...argv], {
		encoding: 'utf8'
	});
	return { status, stdout, stderr };
}

test('each print option answers with its own value', () => {
	assert.deepEqual(run('--print-update-information'), {
		status: 0,
		stdout: UPDATE_INFORMATION,
		stderr: ''
	});
	assert.deepEqual(run('--print-appimage-asset'), {
		status: 0,
		stdout: APPIMAGE_ASSET,
		stderr: ''
	});
});

test('a call without both files is refused with the usage', () => {
	assert.deepEqual(run(), {
		status: 2,
		stdout: '',
		stderr: 'usage: check-appimage-update.cjs <AppImage> <AppImage.zsync>\n'
	});
});
