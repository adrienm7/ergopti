// tools/test/test-lua-data-codegen.cjs

/**
 * ==============================================================================
 * MODULE: Data of the Lua Drivers Test
 * DESCRIPTION:
 * The shared Lua engines trust the data their generators wrote: the prediction
 * parser its work limits, the layout menu the number of its recent rows. The
 * generators refuse a value that would let any text through, or no row at all.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { OUTPUT, read, render } = require('../codegen/codegen-ai-tables-lua.cjs');
const Emulation = require('../codegen/codegen-emulation-defaults-lua.cjs');

const NOT_POSITIVE_WHOLE = [0, 1.5, -1, Infinity, '64', false, null];

test('the tracked AI module holds the shipped tables', () => {
	assert.equal(fs.readFileSync(OUTPUT, 'utf8'), render(read));
});

test('one is the smallest number either takes', () => {
	const ones = Object.fromEntries(Object.keys(read('parser_limits')).map((name) => [name, 1]));
	const text = render((name) => (name === 'parser_limits' ? ones : read(name)));
	for (const name of Object.keys(ones)) assert.match(text, new RegExp(`\\b${name} = 1\\b`));
	assert.match(Emulation.render({ emulation: { recent_count: 1 } }), /\{ recent_count = 1 \}/);
});

for (const name of Object.keys(read('parser_limits')))
	test(`a value of ${name} that is no positive whole number is refused`, () => {
		for (const value of NOT_POSITIVE_WHOLE) {
			const table = (wanted) =>
				wanted === 'parser_limits' ? { ...read(wanted), [name]: value } : read(wanted);
			assert.throws(() => render(table), new RegExp(`${name} must be a positive whole number`));
		}
	});

test('a number of recent layouts that is no positive whole number is refused', () => {
	assert.match(
		Emulation.render({ emulation: { recent_count: 3 } }),
		/^return \{ recent_count = 3 \}$/m
	);
	for (const recent of NOT_POSITIVE_WHOLE)
		assert.throws(() => Emulation.render({ emulation: { recent_count: recent } }), /recent_count/);
	assert.throws(() => Emulation.render({}), /recent_count/);
});
