// tools/test/mutation/tools/mutation-verdicts/python-list.test.js

/**
 * ==============================================================================
 * MODULE: Asking the Interpreter for Python Mutants
 * DESCRIPTION:
 * The list comes back whole, whatever its letters, and a source the
 * interpreter cannot read is an error, never an empty list.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import pythonMutants from '../../../../mutation/python-mutants.cjs';

const { listPythonMutants } = pythonMutants;

test('a source with letters of any alphabet is listed with them', () => {
	assert.deepEqual(
		listPythonMutants("x = 'é𝄞' + a\n").map((mutant) => mutant.original),
		["'é𝄞'", '+']
	);
});

test('a source that does not parse is an error naming why', () => {
	assert.throws(
		() => listPythonMutants('x =\n'),
		/the Python mutants were not listed: .*SyntaxError/s
	);
});
