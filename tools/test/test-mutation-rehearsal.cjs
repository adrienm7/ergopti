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
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');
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
// Either line alone is not a dry run.
for (const line of log.split('\n')) assert.throws(() => dryRunNumbers(line), /no mutant count/);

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

// The budget is read only from the Mutation tests line.
assert.equal(
	mutationBudgetMinutes("timeout-minutes: ${{ matrix.lot == 'Mutation tests' && 90 || 15 }}"),
	90
);
assert.equal(projectedSeconds({ mutants: 3, runMs: 1000 }, 1), 3);

/** The command with Stryker's process replaced: what it asks, and its verdict. */
async function theCommandJudgesTheDryRun() {
	const config = (
		await import(pathToFileURL(path.join(repoPaths.REPO_ROOT, 'stryker.config.mjs')).href)
	).default;
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'rehearsal-'));
	const script = require.resolve('../ci/drills/mutation-rehearsal.cjs');
	const run = (child) => {
		const stub = path.join(work, 'stub.cjs');
		const asked = path.join(work, 'asked.json');
		fs.writeFileSync(
			stub,
			`const fs = require('node:fs');
require('node:child_process').spawnSync = (command, args, options) => {
	fs.writeFileSync(${JSON.stringify(asked)}, JSON.stringify({ command, args, options }));
	const child = ${JSON.stringify(child)};
	if (child.error) child.error = new Error(child.error);
	return child;
};\n`
		);
		const done = spawnSync(process.execPath, ['--require', stub, script], { encoding: 'utf8' });
		return { ...done, asked: JSON.parse(fs.readFileSync(asked, 'utf8')) };
	};
	// Each worker runs one mutant a second, so the budget in seconds is the limit.
	const seconds = budget * 60;
	const stryker = (mutants) =>
		`Instrumented 1 source file(s) with ${mutants} mutant(s)\n` +
		'Initial test run succeeded. Ran 1 tests in 1 second (net 1000 ms, overhead 1 ms).';
	try {
		const fits = seconds * config.concurrency;
		const passed = run({ status: 0, stdout: stryker(fits), stderr: 'noise' });
		assert.equal(passed.status, 0, passed.stderr);
		assert.equal(passed.stderr, 'noise');
		assert.equal(
			passed.stdout,
			`${stryker(fits)}[OK] mutation rehearsal: ${fits} mutants x 1000 ms / ${config.concurrency} worker(s)` +
				` = at least ${seconds} s of the ${seconds} s Mutation tests budget.\n`
		);
		const { command, args, options } = passed.asked;
		assert.equal(command, process.execPath);
		assert.match(args[0], /@stryker-mutator[\\/]core[\\/]/);
		assert.deepEqual(args.slice(1), ['run', '--dryRunOnly']);
		assert.deepEqual(options, {
			cwd: repoPaths.REPO_ROOT,
			encoding: 'utf8',
			maxBuffer: 64 * 1024 * 1024
		});
		const over = run({ status: 0, stdout: '', stderr: stryker(fits + config.concurrency) });
		assert.equal(over.status, 1);
		assert.match(over.stderr, /\[FAIL\] the main mutation lot cannot fit: \d+ mutants/);
		for (const [child, message] of [
			[{ status: 3 }, /\[FAIL\] the Stryker dry run failed with status 3\n/],
			[{ status: null, error: 'spawn refused' }, /\[FAIL\] spawn refused\n/]
		]) {
			const failed = run(child);
			assert.equal(failed.status, 1);
			assert.match(failed.stderr, message);
			assert.equal(failed.stdout, '');
		}
		assertSilentImport(script);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

theCommandJudgesTheDryRun().then(
	() => {},
	(error) => {
		console.error(error);
		process.exitCode = 1;
	}
);

console.log(`[OK] mutation rehearsal: ${budget}-minute budget, Stryker log and projection.`);
