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
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');
const { reachOf, readsUnseen, selectionSince } = require('../lib/carried-evidence.cjs');

const RULES = { isAlwaysRun: (id) => id === 'always', ownerOf: (gate) => `owner of ${gate}` };
const reach = (files, selection = [], checks = []) =>
	reachOf(files, new Map(selection), new Set(checks), RULES);

test('a changed dependency, Node version or runner reaches everything', () => {
	const runner = repoPaths.rel('tools.test', 'run-js-suite.cjs');
	const engine = repoPaths.rel('tools', 'optitest', 'src', 'runner.cjs');
	for (const file of ['package-lock.json', '.node-version', runner, engine])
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

test('a check that asks Git about the commits or copies the tree reads what no record says', () => {
	for (const text of [
		"git(root, ['merge-base', 'HEAD', base])",
		"gitPaths(root, ['rev-list', base])",
		"execFileSync('git', ['log', '-1'])",
		"run('git', ['for-each-ref', '--format=x'])",
		'spawn(`git log -1`)',
		"'refs/remotes/origin/dev'",
		'process.env.VERIFY_CHANGE_SCOPE',
		"git(root, ['show', `HEAD:${file}`])",
		"run('git', ['archive', 'HEAD'])",
		'execSync(`git worktree add ${folder}`)',
		"spawnSync('cp', ['-r', ROOT, folder])",
		'execSync(`tar -c . | (cd ${folder})`)'
	])
		assert.equal(readsUnseen(`plain;\n${text}`), true, text);
	for (const text of [
		"['log', 'info'].map(f)",
		"git(root, ['status'])",
		"git(root, ['ls-files', '-z'])",
		"the 'copy' of a file",
		'scp -r is no copy of the tree',
		' * git log -1 says when.',
		'  // git log -1 says when.',
		'/** git log -1 says when. */'
	])
		assert.equal(readsUnseen(text), false, text);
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
		readFile: (file) => (file === 'commits.lua' ? 'git log -1' : 'code'),
		changedFiles: (range) => {
			asked.push(['files', range]);
			return ['b.txt'];
		},
		diffTextReader: (range) => `text of ${range}`,
		unrecordedChanges: () => [],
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
	assert.equal(isReached('hs', 'commits.lua'), true, 'another commit, another message');
});

test('a test file whose reads are known is reached by them alone', () => {
	const { since } = planner();
	const isReached = since.reached('abc', ['b.txt', 'c.txt']);
	assert.equal(isReached('hs', 'one.lua', new Set(['a.txt', 'c.txt'])), true);
	assert.equal(isReached('js', 'named', new Set(['a.txt'])), false, 'selected, but it reads none');
	assert.equal(isReached('hs', 'commits.lua', new Set(['a.txt'])), true, 'it reads the history');
	for (const file of ['package-lock.json', `${repoPaths.rel('tools.test')}/lib/lua-shards.cjs`])
		assert.equal(since.reached('abc', [file])('hs', 'one.lua', new Set()), true, file);
});

test('a file that came or went reaches everything, whatever the selection says', () => {
	const ranges = [];
	const { since } = planner({
		unrecordedChanges: (range) => {
			ranges.push(range);
			return ['new.txt'];
		}
	});
	const isReached = since.reached('abc', ['new.txt']);
	assert.deepEqual([isReached('js', 'plain'), isReached('hs', 'one.lua')], [true, true]);
	assert.equal(isReached('hs', 'one.lua', new Set()), true, 'it may be looked for');
	assert.deepEqual(ranges, ['abc..HEAD']);
});

test('a test file and a check without history look at the commit, a whole gate at the range', () => {
	const { isBound } = planner().since;
	const bound = ['plain', 'named', 'everywhere', 'historian'].filter((id) => isBound('js', id));
	assert.deepEqual(bound, ['everywhere', 'historian']);
	assert.equal(isBound('ahk-suite', 'one.ahk'), false);
	assert.equal(isBound('hs', 'commits.lua'), true);
	assert.equal(isBound('format', 'whole gate'), true);
});

test('the tests that read the messages of the commits are known as such', () => {
	const read = (file) => fs.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8');
	const { isBound } = planner({ readFile: read }).since;
	const name = 'test_no_coauthor_in_commits';
	for (const [gate, file] of [
		['hs', repoPaths.rel('ergoptia.macos', 'tests', 'meta', 'harness', `${name}.lua`)],
		['ahk-suite', repoPaths.rel('ergoptia.windows', 'tests', 'meta', 'suite', `${name}.ahk`)]
	])
		assert.equal(isBound(gate, file), true, file);
});
