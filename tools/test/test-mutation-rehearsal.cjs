// tools/test/test-mutation-rehearsal.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Rehearsal Test
 * DESCRIPTION:
 * Holds the CI mutation-rehearsal.cjs to the numbers it projects from: the
 * budget ci-common.yml gives the main mutation lot, and Stryker's own log
 * lines. The 2026-12-16 main red (about 5,700 mutants at two workers in a
 * 30-minute lot) must read as a lot that cannot fit.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	mutationBudgetMinutes,
	dryRunNumbers,
	projectedSeconds
} = require('../ci/drills/mutation-rehearsal.cjs');

const workflow = fs.readFileSync(
	require('../lib/repo-paths.cjs').abs('github.workflows', 'ci-common.yml'),
	'utf8'
);

const budget = mutationBudgetMinutes(workflow);
assert.ok(Number.isInteger(budget) && budget > 30, 'the main mutation lot has its own budget');
assert.throws(
	() => mutationBudgetMinutes(workflow.replace(/matrix\.lot == 'Mutation tests'/, 'false')),
	/no longer states/
);

// Stryker 9's log lines, colour codes included.
const log = [
	'\u001b[32m12:11:33 (12388) INFO Instrumenter\u001b[39m Instrumented 19 source file(s) with 5697 mutant(s)',
	'\u001b[32m12:14:09 (12388) INFO DryRunExecutor\u001b[39m Initial test run succeeded. Ran 1 tests in 7 seconds (net 7562 ms, overhead 4 ms).'
].join('\n');
assert.deepEqual(dryRunNumbers(log), { mutants: 5697, runMs: 7562 });
assert.throws(() => dryRunNumbers('Initial test run timed out!'), /no mutant count/);

// The lot that failed on main: two workers, a one-second harness, 30 minutes.
assert.ok(projectedSeconds({ mutants: 5700, runMs: 1000 }, 2) > 30 * 60);
// The same lot at three workers fits the budget main now gives it.
assert.ok(projectedSeconds({ mutants: 5700, runMs: 1000 }, 3) <= budget * 60);

const matrix = require('../ci/scope/js-feature-matrix.cjs');
const inventory = { features: ['menus'] };
for (const [ref, suite] of [
	['refs/heads/main', 'mutation'],
	['refs/heads/dev', 'mutation-rehearsal'],
	['refs/pull/7/merge', 'mutation-rehearsal']
]) {
	const suites = matrix.createMatrix(inventory, ref).include.map((row) => row.suite);
	assert.ok(suites.includes(suite), `${ref} runs ${suite}`);
	assert.equal(
		suites.filter((name) => name.startsWith('mutation')).length,
		1,
		`${ref} runs one mutation lot`
	);
}

console.log(`[OK] mutation rehearsal: ${budget}-minute budget, Stryker log and projection.`);
