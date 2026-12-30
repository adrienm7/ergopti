// tools/test/push_gates/carried_evidence.test.cjs

/**
 * ==============================================================================
 * MODULE: Carried Gate Evidence Units
 * DESCRIPTION:
 * Holds when a pass of an earlier commit still counts for this one: only for a unit
 * nothing changed since reaches. Everything unsure must run again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');
const {
	createCarrier,
	reachOf,
	readsHistory,
	selectionSince
} = require('../lib/carried-evidence.cjs');

const RULES = { isAlwaysRun: (id) => id === 'always', ownerOf: (gate) => `owner of ${gate}` };
const reach = (files, selection = [], checks = []) =>
	reachOf(files, new Map(selection), new Set(checks), RULES);

test('a changed dependency, Node version or runner reaches everything', () => {
	const runner = repoPaths.rel('tools.test', 'run-js-suite.cjs');
	for (const file of ['package-lock.json', '.node-version', runner])
		assert.equal(reach(['a.txt', file])('js', 'any'), true, file);
	for (const file of ['package.json', `old/${runner}`, repoPaths.rel('tools.test', 'test-a.cjs')])
		assert.equal(reach([file])('js', 'any'), false, file);
});

test('a JS check is reached when the change selects it or when it always runs', () => {
	const isReached = reach(['a.txt'], [], ['named']);
	assert.deepEqual(
		['named', 'always', 'other'].map((id) => isReached('js', id)),
		[true, true, false]
	);
});

test('a gate is reached with its owner, whole or by the test files it runs', () => {
	const isReached = reach(
		['a.txt'],
		[
			['format', { changedOnly: true }],
			['hs', { files: ['one.lua'] }],
			['linux', { files: ['one.lua'], unscoped: [] }],
			['ahk-suite', { files: ['one.ahk'], unscoped: ['uncovered.ahk'] }],
			['owner of report-style', {}]
		]
	);
	const asked = [
		['format', 'whole gate', true],
		['hs', 'one.lua', true],
		['hs', 'two.lua', false],
		['linux', 'two.lua', false],
		['ahk-suite', 'two.ahk', true],
		['report-style', 'whole gate', true],
		['go-route-plan', 'whole gate', false]
	];
	for (const [gate, unit, expected] of asked)
		assert.equal(isReached(gate, unit), expected, `${gate} ${unit}`);
});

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

test('a check that asks Git about the commits reads the history', () => {
	const reads = (...texts) =>
		readsHistory({ id: 'x' }, (check) => {
			assert.equal(check.id, 'x');
			return texts.map((source) => ({ source }));
		});
	for (const text of [
		"git(root, ['merge-base', 'HEAD', base])",
		"gitPaths(root, ['rev-list', base])",
		"execFileSync('git', ['log', '-1'])",
		"run('git', ['for-each-ref', '--format=x'])",
		'spawn(`git log -1`)',
		"'refs/remotes/origin/dev'",
		'process.env.VERIFY_CHANGE_SCOPE'
	])
		assert.equal(reads('a plain helper', text), true, text);
	for (const text of [
		"['log', 'info'].map(f)",
		"git(root, ['status'])",
		' * git log -1 says when.',
		'  // git log -1 says when.',
		'/** git log -1 says when. */'
	])
		assert.equal(reads(text), false, text);
});

/** The planner of selectionSince, with what each of its answers was asked. */
function planner(options = {}) {
	const asked = [];
	const checks = [
		{ id: 'plain' },
		{ id: 'everywhere', always: true },
		{ id: 'historian' },
		{ id: 'named' }
	];
	const since = selectionSince({
		checks,
		sourcesOf: ({ id }) => [{ source: id === 'historian' ? 'git log -1' : 'code' }],
		ownerOf: () => 'js',
		changedFiles: (range) => {
			asked.push(['files', range]);
			return ['b.txt'];
		},
		diffTextReader: (range) => `text of ${range}`,
		selectPushGates: (files, { changedText }) => {
			asked.push(['gates', files, changedText]);
			return new Map([['js', {}]]);
		},
		changeCheckIds: (files, changedText) => {
			asked.push(['checks', files, changedText]);
			return new Set(['named']);
		},
		...options
	});
	return { since, asked };
}

test('the changes since a commit are those between it and HEAD, none when it is gone', () => {
	const { since, asked } = planner();
	assert.deepEqual(since.changedSince('abc'), ['b.txt']);
	assert.deepEqual(asked, [['files', 'abc..HEAD']]);
	const gone = () => {
		throw new Error('bad revision');
	};
	assert.equal(planner({ changedFiles: gone }).since.changedSince('abc'), null);
});

test('what is reached comes from the selection of those changes alone', () => {
	const { since, asked } = planner();
	const isReached = since.reached('abc', ['b.txt']);
	assert.deepEqual(asked, [
		['gates', ['b.txt'], 'text of abc..HEAD'],
		['checks', ['b.txt'], 'text of abc..HEAD']
	]);
	assert.deepEqual(
		['plain', 'everywhere', 'historian', 'named', 'removed'].map((id) => isReached('js', id)),
		[false, true, true, true, true]
	);
	assert.equal(isReached('report-style', 'whole gate'), true, 'its owner is selected');
});
