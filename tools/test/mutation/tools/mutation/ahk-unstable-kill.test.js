// tools/test/mutation/tools/mutation/ahk-unstable-kill.test.js

/**
 * ==============================================================================
 * MODULE: A Kill By An Unstable Test
 * DESCRIPTION:
 * On a loaded host a test can fail once by itself. A mutant judged alone is
 * killed only when the same test fails again with it and passes without it, and
 * the kill names that test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { AhkLane } from '../../../../mutation/ahk-lane.cjs';

const SOURCE = 'A := 1';
const STAGE = [
	{ file: 's/first.ahk', test: 'first', ms: 1 },
	{ file: 's/second.ahk', test: 'second', ms: 2 }
];

/** What a run gives when these tests fail, stopped at the first one watched. */
function outcome(names, red, { end = 'exit', fatal = false } = {}) {
	const failed = names.findIndex((name) => red.includes(name));
	const status = (name, at) => {
		if (fatal || (failed !== -1 && at > failed)) return 'unfinished';
		return at === failed ? 'fail' : 'pass';
	};
	return {
		tests: names.map((name, at) => ({ test: name, status: status(name, at) })),
		end: failed === -1 ? end : 'failure',
		fatal,
		unreadable: false
	};
}

/**
 * Judges one mutant alone. Each run takes the next entry of its side, « with » or
 * « without » the mutant: the tests red in it, or the way the whole run ends.
 */
async function judge({ withIt = [], without = [] }) {
	const lane = new AhkLane({
		suite: 's',
		hashes: new Map(STAGE.map(({ file }) => [file, `state of ${file}`])),
		coverage: { noteRed: () => {} }
	});
	let written = SOURCE;
	const runs = [];
	lane.reaching = () => [STAGE, []];
	lane.tree = { write: (_worker, _paths, text) => (written = text), mend: () => [] };
	lane.baseline = async (_worker, stage) => ({
		names: new Set(stage.map(({ test: name }) => name)),
		ms: 1,
		why: new Map()
	});
	lane.launch = async (_worker, stage) => {
		const mutated = written !== SOURCE;
		const names = stage.map(({ test: name }) => name);
		const next = (mutated ? withIt : without).shift() || [];
		runs.push(`${mutated ? 'with' : 'without'} ${names.join('+')}`);
		return Array.isArray(next) ? outcome(names, next) : outcome(names, [], next);
	};
	const mutant = { file: 'f.ahk', source: SOURCE, start: 5, end: 6, replacement: '2', paths: [] };
	const log = console.log;
	const said = [];
	console.log = (line) => said.push(line);
	try {
		const verdict = await lane.judgeMutant(0, mutant, []);
		return { ...verdict, runs, said: said.join('\n') };
	} finally {
		console.log = log;
	}
}

test('a test red once with the mutant and green at its replay kills nothing', async () => {
	const verdict = await judge({ withIt: [['first'], []] });
	assert.equal(verdict.state, 'survived');
	assert.match(verdict.said, /« first ».*unstable/);
});

test('a test also red without the mutant kills nothing, and the others still judge', async () => {
	const verdict = await judge({ withIt: [['first'], ['first'], []], without: [['first']] });
	assert.equal(verdict.state, 'not judged');
	assert.equal(verdict.left, 1);
	assert.deepEqual(verdict.runs.slice(3), ['with second']);
});

test('red twice with the mutant and green without it is a kill that names its test', async () => {
	const verdict = await judge({ withIt: [['second'], ['second']] });
	assert.equal(verdict.state, 'killed');
	assert.deepEqual(verdict.killer, { file: 's/second.ahk', test: 'second' });
	assert.deepEqual(verdict.killers, [['s/second.ahk', 'state of s/second.ahk']]);
	assert.deepEqual(verdict.runs, [
		'with first+second',
		'with first+second',
		'without first+second'
	]);
});

test('a time limit met once is no kill, met twice and not without the mutant is one', async () => {
	const limit = { end: 'limit' };
	assert.equal((await judge({ withIt: [limit, []] })).state, 'survived');
	assert.equal((await judge({ withIt: [limit, limit] })).state, 'timeout');
	assert.equal((await judge({ withIt: [limit, limit], without: [limit] })).state, 'not judged');
});

test('a script that raises as it loads is confirmed like any kill', async () => {
	const fatal = { fatal: true };
	const verdict = await judge({ withIt: [fatal, fatal] });
	assert.equal(verdict.state, 'killed');
	assert.match(verdict.killer.test, /loads/);
	assert.equal(verdict.killer.file, 's/first.ahk, s/second.ahk');
	assert.equal((await judge({ withIt: [fatal, fatal], without: [fatal] })).state, 'not judged');
});
