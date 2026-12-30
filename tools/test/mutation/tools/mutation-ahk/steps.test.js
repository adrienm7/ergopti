// tools/test/mutation/tools/mutation-ahk/steps.test.js

/**
 * ==============================================================================
 * MODULE: What A Judging Process Wrote
 * DESCRIPTION:
 * The lines of a process that judges many mutants, and which of them the next
 * process is given once it ended.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { openMutants, readSteps, refusesNote } from '../../../../mutation/ahk-steps.cjs';
import { saying } from './lib/said.js';

test('a probe gives the places its test evaluates, or says it cannot', () => {
	assert.deepEqual(readSteps('slots\t0,3,12\n').places, [0, 3, 12]);
	assert.equal(readSteps('slots\tunknown\n').places, null);
	assert.equal(readSteps('ready\n').places, null);
});

test('a script refused for a line without a mutant is refused for its notes', () => {
	const owners = [undefined, [], [4]];
	assert.equal(refusesNote({ owners }, { refusedLine: 2 }), true);
	assert.equal(refusesNote({ owners }, { refusedLine: 3 }), false);
	assert.equal(refusesNote({ owners }, { refusedLine: 1 }), false, 'the source itself');
	assert.equal(refusesNote({ owners }, { refusedLine: null }), false);
});

/** What the next processes are given of some mutants, and what is said. */
const next = async (woven, result, owners = []) => {
	const ended = { states: new Map(), stopped: null, refusedLine: null, output: '', ...result };
	const { lines, value } = await saying(() => openMutants({ woven, owners }, ended));
	return { given: value, lines };
};

test('the mutants of a refused line are parted in two, one alone is left out', async () => {
	const refused = { refusedLine: 1 };
	assert.deepEqual((await next([0, 1, 2], refused, [[1, 2]])).given, [[0], [1], [2]]);
	assert.deepEqual((await next([0, 1, 2], refused, [[1]])).given, [[0, 2]]);
	assert.deepEqual((await next([0, 1, 2, 3, 4], refused, [[0, 1, 2, 3, 4]])).given, [
		[],
		[0, 1, 2],
		[3, 4]
	]);
});

test('a process that judged none is said with its last words, and its mutants parted', async () => {
	const words = `${'x'.repeat(50)}${'y'.repeat(300)}`;
	assert.deepEqual(await next([0, 1, 2], { output: `${words}\n` }), {
		given: [[0, 1], [2]],
		lines: [`  windows: a batch of 3 mutants judged none: ${'y'.repeat(300)}`]
	});
	assert.equal((await next([0], {})).lines.length, 1);
	assert.deepEqual(await next([], {}), { given: [[]], lines: [] }, 'one that had none to judge');
	const ended = await next([0, 1], { stopped: 1 });
	assert.deepEqual(ended, { given: [[1]], lines: [] }, 'one that ended on its first mutant');
	const some = await next([0, 1], { states: new Map([[1, 'killed']]) });
	assert.deepEqual(some, { given: [[1]], lines: [] });
});
