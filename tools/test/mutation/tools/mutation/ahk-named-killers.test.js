// tools/test/mutation/tools/mutation/ahk-named-killers.test.js

/**
 * ==============================================================================
 * MODULE: Kills That Name Their Test
 * DESCRIPTION:
 * A verdict keeps which test killed, and a kill kept without that name can be
 * judged again without judging the others.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { BatchJudge } from '../../../../mutation/ahk-batch.cjs';
import { openCache } from '../../../../mutation/cache.cjs';
import { pending } from '../../../../mutation/verdicts.cjs';

const KILLER = { file: 'a.ahk', test: 'killer' };

test('the cache keeps the name of the killing test', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-killer-'));
	try {
		openCache(folder, 'x').judged('k', 'killed', [['a.ahk', '1']], KILLER);
		assert.deepEqual(openCache(folder, 'x').get('k').killer, KILLER);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});

test('a batch kill names its file and test', () => {
	const batches = new BatchJudge({ killStates: () => 'narrow', hashes: new Map() });
	const result = {
		tests: [{ file: 'a.ahk', test: 'killer' }],
		killers: new Map([[1, { index: 0, by: 'test' }]])
	};
	assert.deepEqual(batches.killer(result, 1), { judge: ['a.ahk', 'narrow'], named: KILLER });
});

/**
 * What is judged again of four kept verdicts: a named kill, one of a process of its
 * own without a name, a survivor and a kill a batch kept in its narrow state.
 */
function judgedAgain(namesKillers, rejudge) {
	const known = {
		1: { state: 'killed', tests: [['a.ahk', '1']], killer: KILLER },
		2: { state: 'killed', tests: [['a.ahk', '1']] },
		3: { state: 'survived', tests: [['a.ahk', '1']] },
		4: { state: 'killed', tests: [['a.ahk', 'narrow']] }
	};
	const mutants = Object.keys(known).map((start) => ({
		lanes: ['windows'],
		file: 'f.ahk',
		hash: 'h',
		start
	}));
	const lane = {
		namesKillers,
		select: () => ['a.ahk'],
		hashOf: () => '1',
		// Asked of the file alone: a state is never taken for a file.
		killStateOf: (file) => (file === 'a.ahk' ? 'narrow' : undefined)
	};
	const cache = { get: (id) => known[id.split(':')[3]] };
	const todo = pending('windows', lane, mutants, cache, rejudge);
	assert.deepEqual(mutants[0].killer, KILLER, 'a kept verdict keeps its name');
	return todo.map(({ mutant }) => mutant.start);
}

test('only the kills never confirmed are judged again on request', () => {
	assert.deepEqual(judgedAgain(true, false), []);
	assert.deepEqual(judgedAgain(true, true), ['2']);
	assert.deepEqual(judgedAgain(true), [], 'unless asked, no kept kill is judged again');
	assert.deepEqual(judgedAgain(undefined, true), [], 'a lane that names none keeps its verdicts');
});
