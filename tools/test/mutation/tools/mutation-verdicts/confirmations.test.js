// tools/test/mutation/tools/mutation-verdicts/confirmations.test.js

/**
 * ==============================================================================
 * MODULE: A Survivor Beside A Test That Is Always Red
 * DESCRIPTION:
 * A test that fails without any mutant judges none: a survivor names it apart, and
 * its verdict still ends once that test is repaired.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import confirmModule from '../../../../mutation/confirm.cjs';
import verdicts from '../../../../mutation/verdicts.cjs';
import { saying } from '../mutation-ahk/lib/said.js';

const { Confirmations } = confirmModule;
const { holds } = verdicts;
const states = { a: '1', red: '1' };
const hashOf = (name) => states[name];

/** The confirmations of a lane where one test fails without any mutant. */
async function withRed() {
	const confirmations = new Confirmations();
	await saying(() =>
		confirmations.confirm(
			'red',
			async () => 'killed',
			async () => false
		)
	);
	return confirmations;
}

test('a survivor every test judged is told as it is', async () => {
	const mutant = {};
	const verdict = (await withRed()).survivor(mutant, ['a'], hashOf);
	assert.deepEqual([verdict, mutant], [{ state: 'survived', tests: ['a'] }, {}]);
});

test('a test that is always red is named apart, beside what another lane left out', async () => {
	const mutant = { unrun: ['one (over the ceiling)'] };
	const verdict = (await withRed()).survivor(mutant, ['a', 'red'], hashOf);
	assert.deepEqual(verdict.tests, ['a']);
	assert.deepEqual(mutant.unrun, ['one (over the ceiling)', 'red (red without any mutant)']);
});

test('the kept verdict ends when that test is repaired, and not before', async () => {
	const tests = ['a', 'red'];
	const { state, killers } = (await withRed()).survivor({}, tests, hashOf);
	const known = { state, tests: killers };
	assert.equal(holds(known, tests, hashOf), true);
	assert.equal(
		holds(known, tests, (name) => (name === 'red' ? '2' : '1')),
		false
	);
});
