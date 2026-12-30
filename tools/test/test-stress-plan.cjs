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
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const {
	groupFiles,
	judgeRounds,
	partOf,
	planRounds,
	seeded,
	shortened,
	shuffled
} = require('./lib/stress-plan.cjs');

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

const parts = [1, 2, 3].map((index) => partOf(files, { index, count: 3 }, 7));
assert.deepEqual(parts.flat().sort(), [...files].sort(), 'the parts together are the suite, once');
assert.ok(Math.max(...parts.map((part) => part.length)) <= 8, 'no part is much longer');
assert.notDeepEqual(parts[0], partOf(files, { index: 1, count: 3 }, 8), 'another cut each run');
assert.throws(
	() => partOf(['a'], { index: 2, count: 2 }, 7),
	/no file/,
	'an empty part is refused'
);

// The workflow must ask for every part: a missing one would leave its files untried.
const workflow = YAML.parse(
	fs.readFileSync(path.join(REPO_ROOT, rel('github.workflows', 'unstable-tests.yml')), 'utf8')
);
const asked = workflow.jobs.stress.strategy.matrix.include
	.filter(({ suite }) => suite === 'windows')
	.map(({ part }) => part);
assert.ok(asked.length > 0);
assert.deepEqual(
	asked,
	asked.map((_, at) => `${at + 1}/${asked.length}`),
	'the Windows parts are 1/n to n/n'
);

// The JS suite runs every Python test, where a missing package is red in CI.
const steps = workflow.jobs.stress.steps.map(({ if: when, run }) => ({ when, run }));
const suiteStep = steps.findIndex(({ run }) => run?.includes('stress-tests.cjs'));
const packages = steps.findIndex(({ run }) => run?.includes('run-python-tests.cjs --packages'));
assert.ok(packages !== -1 && packages < suiteStep, 'the Python packages come before the suite');
assert.equal(steps[packages].when, "matrix.suite == 'js'");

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

// A Python traceback says its cause last, and it was the part cut off.
const trace = `Traceback ${'frame '.repeat(200)}\nAssertionError: exit -9`;
assert.ok(shortened(trace).startsWith('Traceback frame'));
assert.ok(shortened(trace).endsWith('AssertionError: exit -9'));
assert.ok(shortened(trace).length < 320);
assert.equal(shortened('one\n  line'), 'one line');

console.log('stress plan: seeded, complete and judged per test.');
