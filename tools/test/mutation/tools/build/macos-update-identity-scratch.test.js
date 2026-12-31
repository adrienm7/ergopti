// tools/test/mutation/tools/build/macos-update-identity-scratch.test.js

/**
 * ==============================================================================
 * MODULE: macOS Update Identity Scratch Folder Tests
 * DESCRIPTION:
 * The scratch folder of macos-update-identity.cjs never decides the release:
 * one already gone at cleanup time does not turn a good application into a
 * refused one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { cli, source } from './lib/macos-release.js';

test('a scratch folder removed by someone else does not fail the check', (t) => {
	// codesign is replaced by one that signs nothing and takes the folder away.
	const preload = `
		const fs = require('fs');
		const path = require('path');
		const childProcess = require('child_process');
		childProcess.spawnSync = (executable, args) => {
			if (executable === '/usr/bin/plutil') return { status: 0, stdout: '{}', stderr: '' };
			const prefix = args[1].slice('--extract-certificates='.length);
			fs.rmSync(path.dirname(prefix), { recursive: true });
			return { status: 0, stdout: '', stderr: '' };
		};`;
	const result = cli(t, 'macos/release/macos-update-identity.cjs', ['app', '/a.app'], { preload });
	// The application is refused for what it lacks, never for the missing folder.
	assert.equal(result.status, 1);
	assert.match(result.stderr, /^::error title=macOS update identity::\/a\.app: the update key is/);
	assert.doesNotMatch(result.stderr, /ENOENT/);
});
