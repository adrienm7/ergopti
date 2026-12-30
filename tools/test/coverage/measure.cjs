// tools/test/coverage/measure.cjs

/**
 * ==============================================================================
 * MODULE: Coverage of the JavaScript, TypeScript and Python Sources
 * DESCRIPTION:
 * Runs the checks of the JavaScript suite and the browser suites with recorders
 * on, and says which lines, functions and branches of the sources none executed.
 *
 * FEATURES & RATIONALE:
 * 1. What each check executed is kept in .coverage-cache/ and counts as long as
 *    the source has the same text, so after a new test only that test is run.
 * 2. A check that is red covers nothing: it is named, and the figure stays low.
 * 3. What stays unseen is written in the documentation of the command (testing/coverage.md
 *    in the app's docs), and no figure hides it.
 *
 * USAGE:
 *   node measure.cjs                      measure every check, then show each area
 *   node measure.cjs --only=<id or file>  measure those checks again, then show
 *   node measure.cjs --missing            measure those no answer is kept of, then show
 *   node measure.cjs --report             show what is kept, run nothing
 *       [--list=<part of a path>]         and every place no check executes there
 *       [--shrink]                        and lower the floor file to what is left
 *       [--check]                         and fail when more is left than it says
 *       [--jobs=<count>]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { Worker } = require('node:worker_threads');
const { pythonExecutable } = require('../../lib/host/python.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');
const { requireCiEquivalentHost } = require('../lib/host-toolchain.cjs');
const { hostJobs, runPool } = require('../lib/job-slots.cjs');
const { coverageChecks } = require('./checks.cjs');
const { openLedger } = require('./ledger.cjs');
const { pythonUnits } = require('./python-recorder.cjs');
const { judge, shrink } = require('./floor.cjs');
const { measuredFiles } = require('./scope.cjs');
const { printAreas, printPlaces } = require('./report.cjs');

/** Where the site's harness keeps its bundles, which hold a map only when made here. */
const BUNDLES = path.join(REPO_ROOT, 'node_modules', '.cache', 'svelte-site-mutation');
const FLAGS = ['report', 'missing', 'shrink', 'check'];
const VALUES = ['only', 'list', 'jobs'];

/** Parses the command line. */
function parseArguments(argv) {
	const options = {};
	for (const argument of argv) {
		const [, name, value] = /^--([a-z]+)(?:=(.+))?$/.exec(argument) || [];
		if (FLAGS.includes(name) && value === undefined) options[name] = true;
		else if (VALUES.includes(name) && value !== undefined) options[name] = value;
		else throw new Error(`unknown or incomplete option ${argument}`);
	}
	if (options.report && options.only) throw new Error('--report runs nothing: drop --only');
	options.jobs = options.jobs === undefined ? hostJobs() : Number(options.jobs);
	if (!Number.isSafeInteger(options.jobs) || options.jobs < 1)
		throw new Error('--jobs is a positive integer');
	return options;
}

/** The checks to run: all, or those named by their id or by a part of their command. */
function chosenChecks(only) {
	const checks = coverageChecks(REPO_ROOT);
	if (!only) return checks;
	const names = only.split(',');
	const chosen = checks.filter(({ id, args }) =>
		names.some((name) => id === name || args.join(' ').includes(name))
	);
	if (chosen.length === 0) throw new Error(`no check is named ${only}`);
	return chosen;
}

/** Ends the check of each worker with this command, which its own group would outlive. */
function endWith(cells) {
	for (const [signal, status] of [
		['SIGINT', 130],
		['SIGTERM', 143],
		['SIGHUP', 129]
	])
		process.once(signal, () => {
			for (const cell of cells) {
				const group = Atomics.load(cell, 0);
				if (group > 0) process.kill(-group, 'SIGKILL');
			}
			process.exit(status);
		});
}

/** Starts a worker and waits until it can measure. */
async function openWorker(data) {
	const worker = new Worker(path.join(__dirname, 'worker.cjs'), { workerData: data });
	let waiter;
	worker.on('message', (message) => waiter.resolve(message));
	worker.on('error', (error) => waiter.reject(error));
	const answer = () => {
		waiter = Promise.withResolvers();
		return waiter.promise;
	};
	await answer();
	return {
		async measure(check) {
			const waiting = answer();
			worker.postMessage(check);
			const { result, error } = await waiting;
			if (error) throw new Error(`${check.id}: ${error}`);
			return result;
		},
		end: () => worker.terminate()
	};
}

/** Measures checks over the workers and keeps each answer as soon as it is there. */
async function measureChecks(checks, { jobs, scope, units, ledger }) {
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'coverage-'));
	const count = Math.min(jobs, checks.length);
	const pythonSources = scope.python.map((file) => ({ file, units: units[file] }));
	const shared = {
		root: REPO_ROOT,
		python: pythonExecutable(),
		scripts: scope.scripts,
		pythonSources
	};
	const cells = Array.from({ length: count }, () => new Int32Array(new SharedArrayBuffer(4)));
	endWith(cells);
	const workers = await Promise.all(
		Array.from({ length: count }, (_, index) => {
			const folder = path.join(base, String(index));
			fs.mkdirSync(folder);
			return openWorker({ ...shared, folder, running: cells[index] });
		})
	);
	const free = [...workers];
	let done = 0;
	const unit = (check) => ({
		seconds: check.seconds,
		run: async () => {
			const worker = free.pop();
			const result = await worker.measure(check);
			free.push(worker);
			ledger.keep(check, result);
			done += 1;
			const state = result.passed ? 'ok' : result.timedOut ? 'TOO LONG' : 'RED';
			console.log(`${done}/${checks.length} ${state} ${check.id} ${result.seconds.toFixed(1)} s`);
			if (!result.passed) console.log(result.tail.replace(/^/gm, '    '));
		}
	});
	const queue = (alone) => checks.filter(({ exclusive }) => exclusive === alone).map(unit);
	await runPool(queue(false), count);
	await runPool(queue(true), 1);
	await Promise.all(workers.map((worker) => worker.end()));
	// A program a check left behind may still write there for a moment.
	fs.rmSync(base, { recursive: true, force: true, maxRetries: 10 });
}

/** Runs the command. */
async function main() {
	const options = parseArguments(process.argv.slice(2));
	const scope = measuredFiles(REPO_ROOT);
	const units = pythonUnits(pythonExecutable(), scope.python);
	const ledger = openLedger(REPO_ROOT, scope, units);
	if (!options.report) {
		requireCiEquivalentHost('coverage');
		fs.rmSync(BUNDLES, { recursive: true, force: true });
		const chosen = chosenChecks(options.only);
		const absent = new Set(ledger.measured(chosen).missing);
		const checks = options.missing ? chosen.filter(({ id }) => absent.has(id)) : chosen;
		await measureChecks(checks, { jobs: options.jobs, scope, units, ledger });
	}
	const measured = ledger.measured(coverageChecks(REPO_ROOT));
	if (options.list) printPlaces(measured, options.list);
	else printAreas(measured);
	if (options.shrink) shrink(measured);
	if (options.check) judge(measured);
}

main().catch((error) => {
	console.error(error.stack);
	process.exit(2);
});
