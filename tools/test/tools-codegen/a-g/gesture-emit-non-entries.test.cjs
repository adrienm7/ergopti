// tools/test/tools-codegen/a-g/gesture-emit-non-entries.test.cjs

/**
 * ==============================================================================
 * MODULE: Gesture Emit Actions Codegen, Values That Are No Action
 * DESCRIPTION:
 * A scalar beside the action tables is skipped, and so is a missing one.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');

test('a value that is no table is skipped', () => {
	const catalogue = { sg_actions: { nothing: null, label: 'text', go: { emit_ahk: '{Home}' } } };
	const run = load('actions/codegen-gesture-emit-actions.cjs', {
		main: true,
		modules: { 'smol-toml': { parse: () => catalogue } }
	});
	assert.equal(run.exit, null, run.errors.join('\n'));
	assert.equal(run.writes.size, 1);
});
