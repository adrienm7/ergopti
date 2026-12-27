// tools/test/lib/equivalents-cases.cjs

/**
 * ==============================================================================
 * MODULE: Listed Equivalent Mutants, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the mutants a configuration names
 * equivalent: which of them a run leaves out, which still run, and which entries
 * are stale.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	acceptEquivalents,
	leaveOutEquivalents,
	nameEquivalents,
	NOT_RERUN
} = require('../../mutation/equivalents.cjs');
const { pending } = require('../../mutation/verdicts.cjs');

const mutant = (text, original, replacement, start) => ({
	file: 'a.lua',
	text,
	original,
	replacement,
	start,
	lanes: ['linux'],
	paths: []
});
const entry = (source, original, replacement, more = {}) => ({
	file: 'a.lua',
	source,
	original,
	replacement,
	...more
});
/** One mutant alone on its line, and two that look alike. */
const listed = () => [
	mutant('local a = 1', '1', '2', 10),
	mutant('return f(0, 0)', '0', '1', 30),
	mutant('return f(0, 0)', '0', '1', 33)
];
const lane = { select: () => ['test.lua'], hashOf: () => 'state' };
const LEFT = ['survived', 'uncovered', 'not judged'];

/** The starts of the mutants a lane is still given, whatever its language. */
function given(mutants, equivalents, checked) {
	nameEquivalents(mutants, equivalents);
	if (!checked) leaveOutEquivalents(mutants);
	return pending('linux', lane, mutants, new Map()).map(({ mutant: { start } }) => start);
}

/** Runs every case. */
function checkEquivalents() {
	const alone = entry('local a = 1', '1', '2');
	const both = entry('return f(0, 0)', '0', '1');
	const second = entry('return f(0, 0)', '0', '1', { occurrence: 2 });

	let mutants = listed();
	assert.deepEqual(given(mutants, [alone], false), [30, 33], 'one entry for one mutant: not run');
	assert.equal(mutants[0].state, NOT_RERUN);
	assert.deepEqual(acceptEquivalents(mutants, [alone], LEFT), [], 'nor is its entry stale');

	mutants = listed();
	assert.deepEqual(given(mutants, [both], false), [10, 30, 33], 'one entry for two: both run');
	mutants[1].state = 'killed';
	mutants[2].state = 'survived';
	assert.deepEqual(acceptEquivalents(mutants, [both], LEFT), [], 'refused, not stale');
	assert.deepEqual(
		mutants.slice(1).map(({ state }) => state),
		['killed', 'survived'],
		'one of the two killed: the entry covers neither'
	);
	mutants = listed();
	given(mutants, [both], false);
	mutants[1].state = 'survived';
	mutants[2].state = 'uncovered';
	assert.deepEqual(acceptEquivalents(mutants, [both], LEFT), []);
	assert.deepEqual(
		mutants.slice(1).map(({ state }) => state),
		['equivalent', 'equivalent']
	);

	mutants = listed();
	assert.deepEqual(given(mutants, [second], false), [10, 30], 'the entry says which one it means');
	assert.deepEqual([mutants[1].occurrence, mutants[2].occurrence], [1, 2]);
	assert.equal(mutants[0].occurrence, undefined);
	mutants = listed();
	assert.deepEqual(given(mutants, [both, second], false), [10, 30, 33], 'two entries: a doubt');

	mutants = listed();
	assert.deepEqual(given(mutants, [alone, second], true), [10, 30, 33], 'a check runs them all');
	Object.assign(mutants[0], { state: 'killed' });
	Object.assign(mutants[1], { state: 'survived' });
	Object.assign(mutants[2], { state: 'not judged' });
	assert.deepEqual(acceptEquivalents(mutants, [alone, second], LEFT), [alone], 'killed: stale');
	assert.deepEqual(
		mutants.map(({ state }) => state),
		['killed', 'survived', 'equivalent']
	);
	mutants = listed();
	given(mutants, [alone], true);
	Object.assign(mutants[0], { state: 'not judged', capped: true });
	assert.deepEqual(acceptEquivalents(mutants, [alone], LEFT), []);
	assert.equal(mutants[0].state, 'not judged', 'one out of time proves nothing of its entry');
	mutants = listed();
	const lost = entry('return f(0, 0)', '0', '1', { occurrence: 3 });
	given(mutants, [lost], false);
	assert.deepEqual(acceptEquivalents(mutants, [lost], LEFT), [lost], 'an entry for no mutant');
}

module.exports = { checkEquivalents };
