// tools/test/tools-codegen/m-s/menu-section-header-fresh.test.cjs

/**
 * ==============================================================================
 * MODULE: Menu Section Header Codegen in a Fresh Checkout
 * DESCRIPTION:
 * The shared output folder is created when the checkout does not hold it, and
 * requiring a personal-data generator writes nothing.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { load } = require('../helpers/memory-sandbox.cjs');
const { freshOutputFs } = require('../helpers/fresh-output-fs.cjs');
const { appPath } = require('../../../lib/paths.cjs');

test('the shared Lua format is written into a new folder', () => {
	const fresh = freshOutputFs();
	// The Windows output folder holds committed files; only the shared one is new.
	fresh.modules.fs.mkdirSync(path.dirname(appPath('windows', '_generated', 'header.ahk')), {
		recursive: true
	});
	load('menu/codegen-menu-section-header.cjs', { main: true, modules: fresh.modules });
	assert.equal(fresh.writes.size, 2);
});

for (const script of [
	'hotstrings/codegen-personal-file-descriptors.cjs',
	'hotstrings/codegen-personal-info-defaults.cjs'
])
	test(`requiring ${script} writes nothing`, () => {
		assert.equal(load(script).writes.size, 0);
	});
