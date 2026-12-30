// tests/carrier.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Results Carried Between Commits
 * DESCRIPTION:
 * A pass of an earlier commit still counts only for a unit nothing changed since
 * reaches. Everything unsure must run again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { createCarrier } = require('../src/carrier.cjs');

const commit = (letter) => letter.repeat(40);
const entry = (units, files = ['a.txt']) => [{ files, units }];
/** A carrier over these records; every commit differs by b.txt, which reaches `reached`. */
const carry = (earlier, options = {}) => {
	const judged = [];
	const carrier = createCarrier({
		earlier,
		files: ['a.txt', 'b.txt'],
		changedSince: (since) => {
			judged.push(since);
			return ['b.txt'];
		},
		reached: (since, changed) => {
			assert.deepEqual(changed, ['b.txt']);
			return (gate, unit) => unit === 'reached';
		},
		...options
	});
	return { judged, kept: (gate, units) => [...carrier(gate, units)] };
};

test('a unit is kept from the newest commit it passed on that nothing since reaches', () => {
	const { kept, judged } = carry([
		{ commit: commit('a'), units: { js: entry(['one', 'reached']) } },
		{ commit: commit('b'), units: { js: [...entry(['one']), ...entry(['two', 'reached'])] } },
		{ commit: commit('c'), units: { hs: entry(['three']) } }
	]);
	assert.deepEqual(kept('js', ['two', 'one', 'reached', 'three']), [
		['one', commit('a')],
		['two', commit('b')]
	]);
	assert.deepEqual(kept('hs', ['three']), [['three', commit('c')]]);
	kept('js', ['two', 'one']);
	assert.deepEqual(judged, [commit('a'), commit('b'), commit('c')], 'each commit is asked once');
});

test('a commit that holds none of the units is not even compared', () => {
	const { kept, judged } = carry([{ commit: commit('a'), units: { js: entry(['one']) } }]);
	assert.deepEqual(kept('js', ['two']), []);
	assert.deepEqual(kept('hs', ['one']), []);
	assert.deepEqual(judged, []);
});

test('a commit this checkout lost, or a file its run did not see, keeps nothing', () => {
	const earlier = [{ commit: commit('a'), units: { js: entry(['one']) } }];
	assert.deepEqual(carry(earlier, { changedSince: () => null }).kept('js', ['one']), []);
	assert.deepEqual(
		carry(earlier, { changedSince: () => null, files: ['a.txt'] }).kept('js', ['one']),
		[]
	);
	assert.deepEqual(carry(earlier, { files: ['a.txt', 'c.txt'] }).kept('js', ['one']), []);
});

test('only the five newest commits are asked', () => {
	const earlier = [...'abcdef'].map((letter) => ({
		commit: commit(letter),
		units: { js: entry([letter]) }
	}));
	assert.deepEqual(carry(earlier).kept('js', ['e', 'f']), [['e', commit('e')]]);
});
