// tools/test/test-ai-tables-lua.cjs

/**
 * ==============================================================================
 * MODULE: AI Tables of the Lua Drivers Test
 * DESCRIPTION:
 * The prediction parser trusts the work limits the generator wrote, so the
 * generator refuses a value that would let any text through or none at all.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { OUTPUT, read, render } = require('../codegen/codegen-ai-tables-lua.cjs');

test('the tracked module holds the shipped tables', () => {
	assert.equal(fs.readFileSync(OUTPUT, 'utf8'), render(read));
});

for (const name of Object.keys(read('parser_limits')))
	test(`a value of ${name} that is no positive whole number is refused`, () => {
		for (const value of [0, 1.5, -1, Infinity, '64', false, null]) {
			const table = (wanted) =>
				wanted === 'parser_limits' ? { ...read(wanted), [name]: value } : read(wanted);
			assert.throws(() => render(table), new RegExp(`${name} must be a positive whole number`));
		}
	});
