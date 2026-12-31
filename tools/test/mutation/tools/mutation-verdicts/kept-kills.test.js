// tools/test/mutation/tools/mutation-verdicts/kept-kills.test.js

/**
 * ==============================================================================
 * MODULE: Why Kept Kills No Longer Hold
 * DESCRIPTION:
 * A run says how many kills of the earlier ones hold and which statements ended the
 * others. Asked only to prove them, it stops when none is left to prove.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import keptKills from '../../../../mutation/kept-kills.cjs';
import { saying } from '../mutation-ahk/lib/said.js';

const { KeptKills, sayKept, stateNotes } = keptKills;

const kill = (...tests) => ({ state: 'killed', tests });
const HEAD = 'the others, with how many each:';

/** Counts verdicts, each with whether it holds. */
function counted(...verdicts) {
	const kept = new KeptKills();
	for (const [known, holds] of verdicts) kept.count(known, holds);
	return kept;
}

/** What the statements of a suite are: those every kill needs, those of each file. */
const suite = (shared, own) => ({
	state: (file) => `${file} ${JSON.stringify([shared, own[file]])}`,
	shared: () => shared,
	own: (file) => own[file]
});

/** The lines on one kill noted in a first suite and lost in a second. */
function linesBetween(before, after) {
	const cache = new Map();
	stateNotes(cache, before)('a');
	return counted([kill(['a', before.state('a')]), false]).lines('windows', cache, (file) =>
		file === 'a' ? [...after.shared(), ...after.own('a')] : undefined
	);
}

test('only the kills an earlier run kept are counted', () => {
	const kept = counted(
		[kill(['a', '1']), true],
		[{ state: 'timeout', tests: [['a', '2']] }, false]
	);
	kept.count(undefined, false);
	kept.count({ state: 'survived', tests: [['a', '1']] }, false);
	assert.deepEqual([kept.total, kept.held, kept.allLost], [2, 1, false]);
	assert.equal(counted().allLost, false, 'a first run lost nothing');
	assert.equal(counted([kill(['a', '1']), false]).allLost, true);
});

test('nothing is said while every kill holds', () => {
	assert.deepEqual(
		counted([kill(['a', '1']), true]).lines('windows', new Map(), () => []),
		[]
	);
});

test('the statements that changed, came or left are named', () => {
	const before = suite([['runner', '1']], {
		a: [
			['table', '1'],
			['old', '1'],
			['same', '1']
		]
	});
	const after = suite([['runner', '2']], {
		a: [
			['table', '2'],
			['new', '1'],
			['same', '1']
		]
	});
	assert.deepEqual(linesBetween(before, after), [
		`  windows: 0 of 1 kept kill(s) hold; what ended ${HEAD}`,
		'    1: runner changed',
		'    1: table changed',
		'    1: old left',
		'    1: new came'
	]);
});

test('the statement that ended most kills comes first, five are named', () => {
	const cache = new Map();
	const own = { a: [['only a', '1']], b: Array.from({ length: 5 }, (_, at) => [`b${at}`, '1']) };
	const before = suite([['table', '1']], own);
	['a', 'b'].forEach(stateNotes(cache, before));
	const kept = counted(...['b', 'a', 'a'].map((file) => [kill([file, before.state(file)]), false]));
	assert.deepEqual(
		kept.lines('windows', cache, () => [['table', '2']]),
		[
			`  windows: 0 of 3 kept kill(s) hold; what ended ${HEAD}`,
			'    3: table changed',
			'    2: only a left',
			'    1: b0 left',
			'    1: b1 left',
			'    1: b2 left',
			'    and 2 other change(s)'
		]
	);
	const five = counted([kill(['b', before.state('b')]), false]);
	const lines = five.lines('windows', cache, () => [['table', '1']]);
	assert.deepEqual([lines.length, lines.at(-1)], [6, '    1: b4 left'], 'five leave no other');
});

test('a test file that is gone and a kill nobody noted are said as such', () => {
	const kept = counted([kill(['gone', '1']), false], [kill(['a', '1']), false]);
	const [, ...lines] = kept.lines('windows', new Map(), (file) => (file === 'a' ? [] : undefined));
	assert.deepEqual(lines, [
		'    1: gone left',
		'    1: unknown: an earlier tool kept it, or a run of that mutant alone'
	]);
});

test('the statements of a state are written once, those every kill needs in one list', () => {
	const writes = [];
	const cache = new Map();
	const set = (key, value) => (writes.push(key), cache.set(key, value));
	const note = stateNotes(
		{ get: (key) => cache.get(key), set },
		suite([['runner', '1']], { a: [['x', '1']], b: [['y', '1']] })
	);
	['a', 'b', 'a'].forEach(note);
	assert.equal(writes.length, 5, writes.join());
});

/** Runs what a lane says of its kept kills; gives what it noted. */
const said = async (kept, mutants, prove) => {
	const noted = [];
	const lane = { statementsOf: () => [], noteKiller: (file) => noted.push(file) };
	const { lines } = await saying(() =>
		sayKept('windows', lane, mutants, kept, { cache: new Map(), prove })
	);
	return { lines, noted };
};

test('asked to prove kept kills none of which holds, the run stops and says it', async () => {
	const lost = () => counted([kill(['a', '1']), false], [kill(['a', '1']), false]);
	await assert.rejects(said(lost(), [], true), /windows: none of the 2 kept kill\(s\) holds/);
	const { lines } = await said(lost(), [], undefined);
	assert.match(lines[0], /^ {2}windows: 0 of 2 kept kill/, 'a plain run judges them again');
	assert.deepEqual((await said(counted(), [], true)).lines, []);
});

test('the test files of the kills that hold are noted, each once', async () => {
	const kept = { kept: true, state: 'killed', tests: ['a', 'b'] };
	const { noted } = await said(counted(), [
		{ ...kept, killer: { file: 'b', test: 't' } },
		{ ...kept, killer: { file: 'b', test: 'u' } },
		{ ...kept, tests: ['c'] },
		{ ...kept, tests: ['survivor'], state: 'survived' },
		{ ...kept, tests: ['new'], kept: undefined }
	]);
	assert.deepEqual(noted, ['b', 'c']);
});
