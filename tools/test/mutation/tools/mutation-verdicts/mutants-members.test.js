// tools/test/mutation/tools/mutation-verdicts/mutants-members.test.js

/**
 * ==============================================================================
 * MODULE: Dots That Read a Member, and Dots That Do Not
 * DESCRIPTION:
 * A member read just before the end of a block does not hide that end, and the
 * spaced dot of AutoHotkey, which joins two texts, is no member at all.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import mutantsModule from '../../../../mutation/mutants.cjs';

const { listMutants } = mutantsModule;

const only = (source, language, operator) =>
	listMutants(source, language)
		.filter((mutant) => mutant.operator === operator)
		.map((mutant) => mutant.original);

test('a function that ends after a member read still closes before the next table key', () => {
	const source = 't = {\n\tf = function() return a.b end;\n\tx = 1\n}';
	assert.deepEqual(only(source, 'lua', 'assignment'), [source]);
});

test('a text AutoHotkey joins to a variable named like a logger is changed', () => {
	assert.deepEqual(only('x := log("said") "abc"', 'ahk', 'string'), ['"abc"']);
	assert.deepEqual(only('x := log . ("abc")', 'ahk', 'string'), ['"abc"']);
});
