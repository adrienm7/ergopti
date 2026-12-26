// tools/ci/drills/mutation-rehearsal.cjs

/**
 * ==============================================================================
 * MODULE: Mutation Rehearsal
 * DESCRIPTION:
 * The full mutation lot runs on main only, so on 2026-12-16 the 1.2.0 release
 * met its broken budget there first, three times. This rehearsal runs on every
 * other ref, in the same Common runner: Stryker's instrumented dry run (the
 * sandbox, the configuration, the instrumented harness), then a projection of
 * the full lot from its own numbers. The projection counts only the harness
 * time of each mutant (the dry run's net time), never Stryker's overhead nor a
 * timed-out loop, so it is a lower bound: it fails only when the main lot
 * cannot fit its budget.
 *
 * USAGE:
 *   npm run test:mutation-rehearsal
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { pathToFileURL } = require('node:url');

const repoPaths = require('../../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const COMMON_WORKFLOW = repoPaths.abs('github.workflows', 'ci-common.yml');

/**
 * Reads the mutation lot's budget from the Common workflow, its one owner.
 * @param {string} workflow Text of ci-common.yml.
 * @returns {number} The budget in minutes.
 */
function mutationBudgetMinutes(workflow) {
	const match =
		/timeout-minutes: \$\{\{ matrix\.lot == 'Mutation tests' && (\d+) \|\| \d+ \}\}/.exec(workflow);
	if (!match) throw new Error('ci-common.yml no longer states the Mutation tests budget');
	return Number(match[1]);
}

/**
 * Reads the dry run's mutant count and harness time from Stryker's log.
 * @param {string} log Stryker's combined output.
 * @returns {{mutants: number, runMs: number}} The counts the projection needs.
 */
function dryRunNumbers(log) {
	const mutants = /Instrumented \d+ source file\(s\) with (\d+) mutant\(s\)/.exec(log);
	const run =
		/Initial test run succeeded\. Ran \d+ tests in .*? \(net (\d+) ms, overhead \d+ ms\)/.exec(log);
	if (!mutants || !run) throw new Error('Stryker printed no mutant count or initial test run');
	return { mutants: Number(mutants[1]), runMs: Number(run[1]) };
}

/**
 * Projects the full lot's lower-bound duration.
 * @param {{mutants: number, runMs: number}} numbers The dry run's numbers.
 * @param {number} concurrency Stryker's worker count.
 * @returns {number} Seconds.
 */
function projectedSeconds(numbers, concurrency) {
	return (numbers.mutants * numbers.runMs) / 1000 / concurrency;
}

async function main() {
	const budget = mutationBudgetMinutes(fs.readFileSync(COMMON_WORKFLOW, 'utf8')) * 60;
	const config = (await import(pathToFileURL(path.join(ROOT, 'stryker.config.mjs')).href)).default;
	// The package exports no bin path; its manifest names the CLI.
	const manifest = require.resolve('@stryker-mutator/core/package.json', { paths: [ROOT] });
	const stryker = path.join(path.dirname(manifest), require(manifest).bin.stryker);
	const run = spawnSync(process.execPath, [stryker, 'run', '--dryRunOnly'], {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 64 * 1024 * 1024
	});
	process.stdout.write(run.stdout || '');
	process.stderr.write(run.stderr || '');
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`the Stryker dry run failed with status ${run.status}`);
	const numbers = dryRunNumbers(`${run.stdout}\n${run.stderr}`);
	const seconds = projectedSeconds(numbers, config.concurrency);
	const summary =
		`${numbers.mutants} mutants x ${numbers.runMs} ms / ${config.concurrency} worker(s)` +
		` = at least ${Math.round(seconds)} s of the ${budget} s Mutation tests budget`;
	if (seconds > budget) throw new Error(`the main mutation lot cannot fit: ${summary}`);
	console.log(`[OK] mutation rehearsal: ${summary}.`);
}

if (require.main === module) {
	main().catch((error) => {
		console.error(`[FAIL] ${error.message}`);
		process.exitCode = 1;
	});
}

module.exports = { mutationBudgetMinutes, dryRunNumbers, projectedSeconds };
