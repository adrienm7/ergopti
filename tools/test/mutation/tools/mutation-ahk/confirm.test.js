// tools/test/mutation/tools/mutation-ahk/confirm.test.js

/**
 * ==============================================================================
 * MODULE: A Kill Seen Twice
 * DESCRIPTION:
 * How a run of a mutant alone is read, and what each way its replays can differ
 * makes of it, with the words that name an unstable test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { confirmKill, readOutcome } from '../../../../mutation/ahk-confirm.cjs';

const NAMES = new Set(['one', 'two']);
/** The state read of a run whose two tests ended so. */
const read = (one, two, how = {}) => {
	const tests = [
		{ test: 'apart', status: 'fail' },
		{ test: 'one', status: one },
		{ test: 'two', status: two }
	];
	const { state, test: name } = readOutcome({ tests, end: 'exit', ...how }, NAMES);
	return `${state} ${name}`;
};

test('a run is read by its end first, then by its watched tests', () => {
	assert.equal(read('pass', 'pass'), 'survived null');
	assert.equal(read('fail', 'unfinished', { end: 'failure' }), 'killed one');
	assert.equal(read('unfinished', 'unfinished', { fatal: true }), 'killed null');
	assert.equal(read('pass', 'unfinished', { end: 'limit' }), 'timeout two');
	assert.equal(read('unfinished', 'unfinished', { unreadable: true }), 'invalid one');
	assert.equal(read('pass', 'unfinished'), 'lost two', 'the process ended by itself');
});

const outcome = (state, name = null, ...green) => ({ state, test: name, passed: new Set(green) });

/** What comes of some runs with the mutant and one without, and what is told. */
async function confirmed(withMutant, clean) {
	const told = [];
	const watched = [];
	const verdict = await confirmKill({
		names: NAMES,
		withMutant: async () => withMutant.shift(),
		without: async (names) => {
			watched.push([...names].join());
			return clean;
		},
		tell: (name, why) => told.push(`${name} ${why}`)
	});
	return { verdict: `${verdict.state} ${verdict.test}`, told, watched: watched.join() };
}

test('the same red twice, and green without the mutant, is a kill', async () => {
	const red = outcome('killed', 'two', 'one');
	assert.deepEqual(await confirmed([red, red], outcome('killed', 'one', 'two')), {
		verdict: 'killed two',
		told: [],
		watched: 'two'
	});
	const lost = outcome('lost', 'two');
	assert.equal(
		(await confirmed([lost, lost], outcome('survived', null, 'two'))).verdict,
		'killed two'
	);
	const limit = outcome('timeout', 'two');
	assert.equal(
		(await confirmed([limit, limit], outcome('survived', null, 'two'))).verdict,
		'timeout two'
	);
});

test('a script that raises as it loads is killed when it loads without the mutant', async () => {
	const fatal = outcome('killed');
	const clean = outcome('survived', null, 'one', 'two');
	assert.deepEqual(await confirmed([fatal, fatal], clean), {
		verdict: 'killed null',
		told: [],
		watched: 'one,two'
	});
	assert.deepEqual(await confirmed([fatal, fatal], outcome('killed', null, 'one')), {
		verdict: 'unstable null',
		told: [],
		watched: 'one,two'
	});
});

test('each way a red does not come back is told by its own words', async () => {
	const red = outcome('killed', 'one');
	const cases = [
		[
			[red, outcome('survived')],
			'survived null',
			'one failed once with the mutant and passed at its replay'
		],
		[
			[red, outcome('killed', 'two')],
			'unstable one',
			'one did not fail again at the replay of the mutant'
		],
		[
			[red, outcome('invalid', 'one')],
			'unstable one',
			'one did not fail again at the replay of the mutant'
		],
		[[red, red], 'unstable one', 'one fails without the mutant too']
	];
	for (const [runs, verdict, words] of cases) {
		const seen = await confirmed(runs, outcome('killed', 'one', 'two'));
		assert.deepEqual([seen.verdict, seen.told], [verdict, [words]]);
	}
	const none = await confirmed([outcome('killed'), red], outcome('survived'));
	assert.deepEqual([none.verdict, none.told], ['unstable null', []], 'no test to name');
	const once = await confirmed([outcome('killed'), outcome('survived')], outcome('survived'));
	assert.deepEqual([once.verdict, once.told], ['survived null', []]);
});
