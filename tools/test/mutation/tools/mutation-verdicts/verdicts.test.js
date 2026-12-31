// tools/test/mutation/tools/mutation-verdicts/verdicts.test.js

/**
 * ==============================================================================
 * MODULE: Which Mutation Verdicts Still Hold
 * DESCRIPTION:
 * A verdict of an earlier run is reused only while the source it judged and the
 * tests that gave it are the same, and a survivor only when every test selected
 * now has met it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import verdicts from '../../../../mutation/verdicts.cjs';

const { cappedByFile, DEAD, holds, isMarked, pending } = verdicts;

const hashes = (table) => (file) => table[file];
const known = (state, ...tests) => ({ state, tests });

test('both a red test and a timeout count as dead', () => {
	assert.deepEqual([...DEAD].sort(), ['killed', 'timeout']);
});

test('no earlier verdict holds nothing', () => {
	assert.equal(holds(undefined, [], hashes({})), false);
	assert.equal(holds(null, ['a'], hashes({ a: '1' })), false);
});

test('a verdict dies with a test that changed', () => {
	for (const state of ['killed', 'timeout', 'survived']) {
		const verdict = known(state, ['a', '1'], ['b', '1']);
		assert.equal(holds(verdict, ['a', 'b'], hashes({ a: '1', b: '1' })), true, state);
		assert.equal(holds(verdict, ['a', 'b'], hashes({ a: '1', b: '2' })), false, state);
		assert.equal(holds(verdict, ['a', 'b'], hashes({ a: '1' })), false, `${state}, test gone`);
	}
});

test('a killed mutant keeps its verdict whatever tests are selected now', () => {
	for (const state of DEAD)
		assert.equal(holds(known(state, ['a', '1']), ['b', 'c'], hashes({ a: '1' })), true, state);
});

test('a survivor must have met every test selected now', () => {
	const verdict = known('survived', ['a', '1'], ['b', '1']);
	const all = hashes({ a: '1', b: '1', c: '1' });
	assert.equal(holds(verdict, ['a'], all), true);
	assert.equal(holds(verdict, ['a', 'c'], all), false);
});

test('the narrower state of a test keeps a dead verdict, never a survivor', () => {
	const changed = hashes({ a: 'new' });
	const narrow = () => 'old';
	assert.equal(holds(known('killed', ['a', 'old']), ['a'], changed, narrow), true);
	assert.equal(holds(known('timeout', ['a', 'old']), ['a'], changed, narrow), true);
	assert.equal(holds(known('survived', ['a', 'old']), ['a'], changed, narrow), false);
	assert.equal(holds(known('killed', ['a', 'other']), ['a'], changed, narrow), false);
});

test('without a narrower state, an unknown test hash is not held', () => {
	assert.equal(holds(known('killed', ['a', 'old']), ['a'], hashes({ a: 'new' })), false);
});

const mutant = (more = {}) => ({
	file: 'a.lua',
	hash: 'h1',
	start: 4,
	end: 5,
	replacement: '2',
	lanes: ['linux'],
	paths: ['a.lua'],
	...more
});

/** A lane selecting the given tests, each in the state the table says. */
const lane = (tests, table = {}) => ({
	select: () => tests,
	hashOf: (file) => table[file] ?? '1'
});

/** Runs a mutant once to learn its cache key, then stores a verdict there. */
function remember(subject, state, tests, name = 'linux') {
	const cache = new Map();
	const [{ id }] = pending(name, lane(['t']), [{ ...subject }], cache);
	cache.set(id, { state, tests });
	return cache;
}

test('a mutant of the same source and place reuses its verdict', () => {
	const cache = remember(mutant(), 'killed', [['t', '1']]);
	const subject = mutant();
	assert.deepEqual(pending('linux', lane(['t']), [subject], cache), []);
	assert.equal(subject.state, 'killed');
	assert.equal(subject.kept, true);
	assert.deepEqual(subject.tests, ['t']);
});

test('a changed source, place, replacement, file or lane judges the mutant again', () => {
	const cache = remember(mutant(), 'killed', [['t', '1']]);
	for (const changed of [
		{ hash: 'h2' },
		{ start: 3 },
		{ end: 6 },
		{ replacement: '3' },
		{ file: 'b.lua' }
	]) {
		const subject = mutant(changed);
		const todo = pending('linux', lane(['t']), [subject], cache);
		assert.equal(todo.length, 1, JSON.stringify(changed));
		assert.equal(subject.state, undefined, JSON.stringify(changed));
	}
	const other = mutant({ lanes: ['macos'] });
	assert.equal(pending('macos', lane(['t']), [other], cache).length, 1);
});

test('the job left to run carries the mutant and the tests selected', () => {
	const subject = mutant();
	const [job] = pending('linux', lane(['t', 'u']), [subject], new Map());
	assert.equal(job.mutant, subject);
	assert.deepEqual(job.tests, ['t', 'u']);
});

test('a survivor meeting a new test is judged again', () => {
	const cache = remember(mutant(), 'survived', [['t', '1']]);
	assert.equal(pending('linux', lane(['t']), [mutant()], cache).length, 0);
	assert.equal(pending('linux', lane(['t', 'u']), [mutant()], cache).length, 1);
});

test('a lane with a narrower state keeps the verdict of an edited test', () => {
	const cache = remember(mutant(), 'killed', [['t', 'kill']]);
	const edited = lane(['t'], { t: 'edited' });
	assert.equal(pending('linux', edited, [mutant()], cache).length, 1);
	const narrow = { ...edited, killStateOf: (file) => (file === 't' ? 'kill' : undefined) };
	assert.equal(pending('linux', narrow, [mutant()], cache).length, 0);
});

test('a kept kill is in doubt for a time limit or an unsteady test, until confirmed', () => {
	const steady = { ...lane(['t', 'm/a_test.go#TestOne']), confirmations: {} };
	const left = (state, test, more = {}, asked = steady) => {
		const cache = remember(mutant(), state, [[test, '1']]);
		for (const verdict of cache.values()) Object.assign(verdict, more);
		const unsteady = new Set(['t', 'm/a_test.go']);
		return pending('linux', asked, [mutant()], cache, false, unsteady).length;
	};
	assert.equal(left('killed', 't'), 1);
	assert.equal(left('killed', 'm/a_test.go#TestOne'), 1, 'a Go test goes with its file');
	assert.equal(left('killed', 'other'), 0);
	assert.equal(left('timeout', 'other'), 1);
	assert.equal(left('timeout', 't', { confirmed: true }), 0);
	assert.equal(left('killed', 't', {}, lane(['t'])), 0, 'a lane that confirms nothing');
});

test('only a kept kill that no second run confirmed is alleged', () => {
	/** Whether a kept verdict is said to come from one failure nothing confirmed. */
	const alleged = (state, asked, more = {}) => {
		const cache = remember(mutant(), state, [['t', '1']]);
		for (const verdict of cache.values()) Object.assign(verdict, more);
		const subject = mutant();
		pending('linux', asked, [subject], cache);
		assert.equal(subject.kept, true);
		return subject.alleged;
	};
	const confirming = { ...lane(['t']), confirmations: {} };
	assert.equal(alleged('killed', confirming), true);
	assert.equal(alleged('timeout', confirming), true);
	assert.equal(alleged('killed', confirming, { confirmed: true }), false);
	assert.equal(alleged('survived', confirming), false, 'nothing failed');
	assert.equal(alleged('killed', lane(['t'])), false, 'a lane that confirms nothing');
	const proving = { ...lane(['t']), proveKill() {} };
	assert.equal(alleged('killed', proving), true);
	assert.equal(alleged('killed', proving, { confirmed: true }), false);
	assert.equal(alleged('timeout', proving), false, 'it always replayed those');
});

test('a kept survivor of a lane that shares its runs is unsure until marked', () => {
	const shared = { ...lane(['t']), confirmations: {}, inRuns: true };
	const read = (state, asked, more = {}, survivors = false) => {
		const cache = remember(mutant(), state, [['t', '1']]);
		for (const verdict of cache.values()) Object.assign(verdict, more);
		const subject = mutant();
		const args = [subject, cache, false, null, undefined, survivors];
		const todo = pending('linux', asked, [args[0]], ...args.slice(1));
		return [todo.length, subject.unsure];
	};
	assert.deepEqual(read('survived', shared), [0, true]);
	assert.deepEqual(read('survived', shared, {}, true), [1, undefined]);
	assert.deepEqual(read('survived', shared, { confirmed: true }, true), [0, false]);
	assert.deepEqual(read('killed', shared, {}, true), [0, false], 'a kill stays');
	assert.deepEqual(read('survived', lane(['t']), {}, true), [0, false], 'one test to a run');
});

test('a verdict is marked when it was confirmed, or met every test of its runs', () => {
	const confirming = { confirmations: {} };
	const shared = { ...confirming, inRuns: true };
	assert.deepEqual(
		['killed', 'timeout', 'survived'].map((state) => isMarked(confirming, state)),
		[true, true, false]
	);
	assert.deepEqual(
		['killed', 'survived', 'invalid'].map((state) => isMarked(shared, state)),
		[true, true, false]
	);
	assert.equal(isMarked({}, 'killed'), false);
});

test('a mutant of another lane, settled or already dead is not run', () => {
	const elsewhere = mutant({ lanes: ['macos'] });
	const settled = mutant({ settled: true, state: 'x' });
	const killed = mutant({ state: 'killed' });
	const slow = mutant({ state: 'timeout' });
	const all = [elsewhere, settled, killed, slow];
	assert.deepEqual(pending('linux', lane(['t']), all, new Map()), []);
	assert.equal(elsewhere.state, undefined);
});

test('a mutant no test reaches is uncovered, unless an earlier lane said more', () => {
	const unreached = mutant();
	const survivor = mutant({ state: 'survived' });
	assert.deepEqual(pending('linux', lane([]), [unreached, survivor], new Map()), []);
	assert.equal(unreached.state, 'uncovered');
	assert.equal(survivor.state, 'survived');
});

test('a survivor of one lane is run by the next', () => {
	const subject = mutant({ state: 'survived' });
	assert.equal(pending('linux', lane(['t']), [subject], new Map()).length, 1);
});

test('no mutant cut by the time budget names no file', () => {
	assert.deepEqual(cappedByFile([]), []);
	assert.deepEqual(cappedByFile([{ file: 'a', left: 2, capped: false }]), []);
});

test('the files are named by how many mutants the budget cut, with the most tests left', () => {
	const cut = (file, left) => ({ file, left, capped: true });
	const lines = cappedByFile([
		cut('one', 7),
		cut('two', 3),
		cut('two', 40),
		cut('two', 9),
		{ file: 'two', left: 99, capped: false }
	]);
	assert.equal(lines.length, 3);
	assert.match(lines[0], /time budget/);
	assert.equal(lines[1], '  3 mutant(s), up to 40 tests not run: two');
	assert.equal(lines[2], '  1 mutant(s), up to 7 tests not run: one');
});
