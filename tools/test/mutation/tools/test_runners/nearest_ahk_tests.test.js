// tools/test/mutation/tools/test_runners/nearest_ahk_tests.test.js

/**
 * ==============================================================================
 * MODULE: The AutoHotkey Tests Nearest To A Change
 * DESCRIPTION:
 * Which names a diff changes or takes away, and the order that puts the test that
 * must fail first and loses none.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('test', 'lib', 'nearest-ahk-tests.cjs');
const DRIVER = repoPaths.rel('ergoptia.windows');
const nearest = (fakes = {}) =>
	load(SCRIPT, {
		fakes: { fs: { existsSync: () => false }, child_process: {}, '#paths': repoPaths, ...fakes }
	}).exports;
const { changedNames, nearestFirst } = nearest();

/** What a diff changes and removes, as plain lists. */
const names = (...lines) => {
	const { changed, removed } = changedNames(lines.join('\n'));
	return [changed.bare, changed.methods, removed.bare, removed.methods].map((set) => [...set]);
};

test('a function, a method and a class are named by the line that defines them', () => {
	assert.deepEqual(names('+Open(A) {'), [['open'], [], [], []]);
	assert.deepEqual(names('+Open(A) { ; why'), [['open'], [], [], []]);
	assert.deepEqual(names('+Open(A, B := F(1))=> A'), [['open'], [], [], []]);
	assert.deepEqual(
		names('+Open(A)'),
		[['open'], [], [], []].map(() => [])
	);
	assert.deepEqual(names('+	static Open(A) {'), [[], ['open'], [], []]);
	assert.deepEqual(names('+	Open(A) {'), [[], ['open'], [], []]);
	assert.deepEqual(names('+class Menu {'), [['menu'], [], [], []]);
	assert.deepEqual(names('+	class Menu extends Gui {'), [['menu'], [], [], []]);
	const none = [[], [], [], []];
	for (const line of [
		'+	if(Ready) {',
		'+	While(Ready) {',
		'+	Open(A)',
		'+	Open(A) { return 1 }',
		'+	Open(A',
		'+	x := Open(A) {',
		'+	Get(Key) {',
		'+	__New() {',
		'+	HasProp(Name) {',
		'+	Push(A) {',
		'+	Write(A) {',
		'+	x := 1',
		' Open(A) {',
		'+++ b/open.ahk',
		'--- a/open.ahk'
	])
		assert.deepEqual(names(line), none, line);
	for (const word of ['if', 'while', 'for', 'loop', 'switch', 'catch', 'until', 'return'])
		assert.deepEqual(names(`+	${word}(Ready) {`), none, word);
	const members =
		'__new __delete __get __set __call __item __enum __init call bind get set has clear clone ' +
		'count delete length push pop insertat removeat hasprop hasmethod hasownprop defineprop add ' +
		'show hide destroy close read write';
	for (const member of members.split(' '))
		assert.deepEqual(names(`+	${member}(Given) {`), none, member);
	assert.deepEqual(names('+Get(Key) {'), [['get'], [], [], []], 'a function has that name alone');
});

test('a hunk names the function or the class it is in', () => {
	assert.deepEqual(names('@@ -1,2 +1,2 @@ Open(A) {', '+	x := 1'), [['open'], [], [], []]);
	assert.deepEqual(names('@@ -1 +1 @@ class Menu {'), [['menu'], [], [], []]);
	assert.deepEqual(names('@@ -1 +1 @@ x := 1'), [[], [], [], []]);
});

test('a name is removed only when the diff does not write it again', () => {
	assert.deepEqual(names('-Open(A) {', '+Shut(A) {', '-	Go() {'), [
		['open', 'shut'],
		['go'],
		['open'],
		['go']
	]);
	assert.deepEqual(names('-Open(A) {', '+Open(A, B) {'), [['open'], [], [], []]);
	assert.deepEqual(names('-Open(A) {\r', '+	Open(A) {\r'), [['open'], ['open'], ['open'], []]);
});

/** The order of some tests for a change. */
const order = (sources, diff, { appended = [], changed = [] } = {}) =>
	nearestFirst(
		Object.keys(sources).filter((file) => !appended.includes(file)),
		appended,
		{
			changed: new Set(changed),
			names: changedNames(diff.join('\n')),
			read: (file) => sources[file]
		}
	);

test('a call of a removed name comes first, then the tests written, then the calls', () => {
	const sources = {
		far: 'x := 1',
		calls: 'Shut(1)',
		written: 'x := 2',
		removed: 'open(1)',
		both: 'Shut(1), Open(1)'
	};
	const diff = ['-Open(A) {', '+Shut(A) {'];
	assert.deepEqual(order(sources, diff, { changed: ['written', 'removed'] }), [
		'removed',
		'both',
		'written',
		'calls',
		'far'
	]);
});

test('a method is called behind a dot, a function without one, a quoted name is either', () => {
	const sources = { far: 'x', wrong: 'Go()', near: 'M.Go()', quoted: 'F("Go")' };
	assert.deepEqual(order(sources, ['+	Go() {']), ['near', 'quoted', 'far', 'wrong']);
	const bare = { far: 'x', wrong: 'M.Go()', near: 'Go()', quoted: '"go"', part: 'Gone() "Go x"' };
	assert.deepEqual(order(bare, ['+Go() {']), ['near', 'quoted', 'part', 'far', 'wrong']);
});

test('a test the runner appends is listed before those that name nothing, and once', () => {
	const sources = { a: 'x', near: 'Go()', far: 'x' };
	const appended = { appended: ['near', 'far'] };
	assert.deepEqual(order(sources, ['+Go() {'], appended), ['near', 'far', 'a']);
	const read = (file) => sources[file];
	const given = { changed: new Set(), names: changedNames('+Go() {'), read };
	assert.deepEqual(nearestFirst(['near', 'a'], ['near'], given), ['near', 'a']);
});

/** Orders some tests with a git that answers as told. */
function ordered(files, range, answer = {}) {
	const calls = [];
	const tests = path.join(REPO, DRIVER, 'tests');
	const meta = ['test_near.ahk', 'test_far.ahk', 'helper.ahk', 'sub/test_in.ahk'];
	const sources = {
		'meta/test_near.ahk': 'Go()',
		'meta/helper.ahk': 'Go()',
		'meta/sub/test_in.ahk': 'Go()',
		'unit/a.ahk': 'x',
		'unit/b.ahk': 'Go()'
	};
	const read = (file) => sources[path.relative(tests, file).split(path.sep).join('/')];
	const { nearestAhkTests } = nearest({
		fs: {
			existsSync: (file) => read(file) !== undefined,
			readFileSync: (file, encoding) => (assert.equal(encoding, 'utf8'), read(file))
		},
		'../../lib/drivers/driver-files.cjs': {
			filesUnder(folder) {
				assert.equal(folder, path.join(tests, 'meta'));
				return meta.map((name) => path.join(folder, name));
			}
		},
		child_process: {
			spawnSync(...call) {
				calls.push(call);
				const isNames = call[1].includes('--name-only');
				const stdout = isNames
					? `${DRIVER}/tests/unit/c.ahk\0`
					: '@@ -1 +1 @@ Go() {\n@@ -3 +3 @@ Mutated() {\n';
				return { status: 0, stdout, ...answer };
			}
		}
	});
	return { list: nearestAhkTests(files, range), calls };
}

test('the change is read from git, in the range or the working tree', () => {
	const files = ['gone', 'a', 'b', 'c'].map((name) => `${DRIVER}/tests/unit/${name}.ahk`);
	const { list, calls } = ordered(files, 'x..y');
	assert.deepEqual(
		list.map((file) => file.slice(`${DRIVER}/tests/`.length)),
		[
			'unit/c.ahk',
			'unit/b.ahk',
			'meta/test_near.ahk',
			'meta/sub/test_in.ahk',
			'meta/test_far.ahk',
			'unit/gone.ahk',
			'unit/a.ahk'
		]
	);
	const options = { cwd: REPO, encoding: 'utf8', maxBuffer: Infinity };
	assert.deepEqual(calls, [
		['git', ['diff', '--no-renames', '--name-only', '-z', 'x..y', '--'], options],
		[
			'git',
			[
				...['diff', '--no-renames', '--unified=0', 'x..y', '--'],
				`${DRIVER}/*.ahk`,
				`:(exclude)${DRIVER}/tests/*`
			],
			options
		]
	]);
	assert.equal(ordered(files, null).calls[0][1][4], 'HEAD');
});

test('a git that fails orders nothing', () => {
	assert.throws(() => ordered([], null, { status: 1, stderr: 'bad range' }), {
		message: 'bad range'
	});
	assert.throws(() => ordered([], null, { status: null, error: new Error('ENOENT') }), /ENOENT/);
});
