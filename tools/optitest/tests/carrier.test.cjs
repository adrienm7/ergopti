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
const { MAX_CHANGED, createCarrier } = require('../src/carrier.cjs');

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

test('a commit too many files away keeps nothing, and its selection is not asked', () => {
	const earlier = [{ commit: commit('a'), units: { js: entry(['one']) } }];
	const asked = [];
	const keptAfter = (count) =>
		carry(earlier, {
			files: ['a.txt'],
			changedSince: () => Array.from({ length: count }, (_, i) => `${i}.txt`),
			reached: (since, changed) => {
				asked.push(changed.length);
				return () => false;
			}
		}).kept('js', ['one']);
	assert.deepEqual(keptAfter(MAX_CHANGED), [['one', commit('a')]]);
	assert.deepEqual(keptAfter(MAX_CHANGED + 1), []);
	assert.deepEqual(asked, [MAX_CHANGED]);
	assert.equal(MAX_CHANGED, 500, 'as measured: past it, judging costs more than running');
});

test('only the five newest commits are asked', () => {
	const earlier = [...'abcdef'].map((letter) => ({
		commit: commit(letter),
		units: { js: entry([letter]) }
	}));
	assert.deepEqual(carry(earlier).kept('js', ['e', 'f']), [['e', commit('e')]]);
});

test('a unit that looks at the commit alone is kept whatever the files asked', () => {
	const earlier = [{ commit: commit('a'), units: { js: entry(['free', 'bound', 'reached']) } }];
	const options = {
		files: ['a.txt', 'c.txt'],
		isBound: (gate, unit) => {
			assert.equal(gate, 'js');
			return unit === 'bound';
		}
	};
	const { kept } = carry(earlier, options);
	assert.deepEqual(kept('js', ['free', 'bound', 'reached']), [['free', commit('a')]]);
});

test('what a unit opened is given to who judges it', () => {
	const asked = [];
	const opened = new Set(['x']);
	const earlier = [
		{
			commit: commit('a'),
			units: { js: entry(['one', 'two']) },
			openedBy: (gate, unit) => (gate === 'js' && unit === 'one' ? opened : null)
		},
		{ commit: commit('b'), units: { js: entry(['two']) } }
	];
	const reached = (since) => (gate, unit, files) => {
		asked.push([since[0], gate, unit, files]);
		return since === commit('a') && unit === 'two';
	};
	assert.deepEqual(carry(earlier, { reached }).kept('js', ['one', 'two']), [
		['one', commit('a')],
		['two', commit('b')]
	]);
	assert.deepEqual(asked, [
		['a', 'js', 'one', opened],
		['a', 'js', 'two', null],
		['b', 'js', 'two', null]
	]);
});
