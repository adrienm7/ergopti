// tools/test/tools-codegen/a-g/brightness-actions-surrogate.test.cjs

/**
 * ==============================================================================
 * MODULE: Brightness Data Surrogates
 * DESCRIPTION:
 * Only a byte fits a Lua decimal escape: a code above it is written as the
 * character, never as an escape Lua refuses.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { shared } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');

const SOURCE = shared('shortcuts', 'data', 'actions', 'brightness.json');
const TARGET = repoPaths.abs('actions', '_generated', 'common', 'brightness_actions_data.lua');

test('a lone surrogate is written as itself, a control character as a byte', () => {
	const run = load('actions/codegen-brightness-actions.cjs', {
		files: { [SOURCE]: JSON.stringify({ high: '\ud800', low: '\u0001' }) }
	});
	const text = run.writes.get(TARGET);
	assert.ok(text.includes('["high"] = "\ud800",'), text);
	assert.ok(text.includes('["low"] = "\\001",'), text);
});
