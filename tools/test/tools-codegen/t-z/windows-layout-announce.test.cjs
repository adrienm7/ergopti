// tools/test/tools-codegen/t-z/windows-layout-announce.test.cjs

/**
 * ==============================================================================
 * MODULE: Windows Keyboard Layout Codegen, Announcement
 * DESCRIPTION:
 * The generator says what it is doing before the sources are built, and then
 * how many files it wrote.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

test('the run is announced, then its file count', () => {
	const run = load('layouts/codegen-windows-keyboard-layout.cjs', { main: true });
	assert.equal(run.logs.length, 2);
	assert.equal(
		run.logs[0],
		'codegen:windows-keyboard-layout — generating the keyboard layout DLL sources…'
	);
	assert.ok(run.logs[1].includes(`wrote ${run.writes.size} files to `), run.logs[1]);
});
