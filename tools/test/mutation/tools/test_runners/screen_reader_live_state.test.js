// tools/test/mutation/tools/test_runners/screen_reader_live_state.test.js

/**
 * ==============================================================================
 * MODULE: A Live State The Screen Reader Walk Runs Twice
 * DESCRIPTION:
 * A new problem of a live region is dropped only by a second run that did not
 * find it.
 *
 * ROOT CAUSE ENCODED:
 * A second run whose own steps failed answered nothing, and the state was then
 * reported as not run: the problem the first run had heard was lost, and the walk
 * ended green. The heading walk already kept its problems in that case.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { confirmedLive } = require('../../../screen-reader/run.cjs');

const heard = (...problems) => ({ texts: ['Saved'], said: ['Save'], problems });
const isNew = (problem) => problem !== 'known';

/** Runs a state whose runs answer these in turn; an Error is a run that fails. */
async function confirmed(...answers) {
	let runs = 0;
	const live = await confirmedLive(async () => {
		const answer = answers[runs++];
		if (answer instanceof Error) throw answer;
		return answer;
	}, isNew);
	return { live, runs };
}

test('a state without a new problem runs once', async () => {
	for (const only of [heard(), heard('known')])
		assert.deepEqual(await confirmed(only), { live: only, runs: 1 });
});

test('a new problem the second run did not find is dropped, a known one is kept', async () => {
	const { live, runs } = await confirmed(heard('known', 'once', 'twice'), heard('twice'));
	assert.deepEqual([live, runs], [heard('known', 'twice'), 2]);
});

test('a second run that fails drops no problem', async () => {
	const { live } = await confirmed(heard('known', 'new'), new Error('the window was lost'));
	assert.deepEqual(live, heard('known', 'new'));
});

test('a state that cannot run at all says so', async () => {
	await assert.rejects(confirmed(new Error('no such button')), /no such button/);
});
