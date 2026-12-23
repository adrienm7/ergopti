// tools/test/test-stress-plan.cjs

/**
 * ==============================================================================
 * MODULE: Stress Plan Tests
 * DESCRIPTION:
 * The stress run must be replayable from its seed, must run every file in every
 * round, and must tell a test that gives two answers from one that always fails:
 * confusing the two either hides a defect or accuses a sound test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { groupFiles, judgeRounds, planRounds, seeded, shuffled } = require('./lib/stress-plan.cjs');

const conditions = ['cpu', 'disk', 'memory', 'no-ipv6', 'no-network'];
const options = { seed: 42, rounds: 10, conditions, perRound: 2 };
const plan = planRounds(options);
assert.deepEqual(plan, planRounds(options), 'one seed plans one run');
assert.notDeepEqual(plan, planRounds({ ...options, seed: 43 }), 'another seed plans another run');
assert.equal(new Set(plan.map((round) => round.seed)).size, 10, 'each round has its own order');
for (const { conditions: chosen } of plan)
	assert.equal(new Set(chosen).size, 2, 'a round combines distinct conditions');
for (const name of conditions)
	assert.ok(
		plan.filter((round) => round.conditions.includes(name)).length >= 3,
		`${name} is dealt as often as the others`
	);
assert.deepEqual(
	planRounds({ ...options, conditions: [] }).map((round) => round.conditions),
	Array(10).fill([]),
	'a run may change the order alone'
);
for (const seed of [0, -1, 1.5, 2147483647, NaN])
	assert.throws(() => seeded(seed), /whole number/, `seed ${seed} could not be replayed`);

const files = Array.from({ length: 23 }, (_, index) => `test_${index}.lua`);
const groups = groupFiles(files, 5, 7);
assert.equal(groups.length, 5);
assert.deepEqual(groups.flat().sort(), [...files].sort(), 'every file runs exactly once');
assert.notDeepEqual(groups.flat(), files, 'in another order');
assert.deepEqual(groups, groupFiles(files, 5, 7), 'the order of a seed is stable');
// The two test runners pin the same order for the same seed.
assert.deepEqual(shuffled(['a', 'b', 'c', 'd', 'e'], seeded(7)), ['c', 'b', 'a', 'd', 'e']);

const round = (number, ran, red) => ({
	round: number,
	seed: number,
	conditions: ['cpu'],
	ran,
	red: new Map(red.map((unit) => [unit, `why ${unit}`]))
});
const verdict = judgeRounds([
	round(1, ['varies', 'broken', 'sound'], ['broken']),
	round(2, ['varies', 'broken', 'sound'], ['varies', 'broken']),
	round(3, ['varies', 'broken', 'sound'], ['broken'])
]);
assert.deepEqual(
	verdict.unstable.map((entry) => [entry.unit, entry.reds.length, entry.rounds]),
	[['varies', 1, 3]]
);
assert.deepEqual(verdict.unstable[0].reds, [
	{ round: 2, seed: 2, conditions: ['cpu'], detail: 'why varies' }
]);
assert.deepEqual(
	verdict.failing.map((entry) => entry.unit),
	['broken'],
	'a test red in every round is a failure, not an unstable test'
);

console.log('stress plan: seeded, complete and judged per test.');
