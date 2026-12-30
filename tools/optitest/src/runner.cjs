// src/runner.cjs

/**
 * ==============================================================================
 * MODULE: Runner Of The Checks
 * DESCRIPTION:
 * Runs a list of checks, one after another or several at once, and says of each what
 * it did as soon as it ends.
 *
 * FEATURES & RATIONALE:
 * 1. Several at once share one queue, longest first: fixed shares left runners idle
 *    while another ended with the slow checks.
 * 2. A check prints everything when it ends, so two never mix their lines.
 * 3. An exclusive check, one that writes where another may look, runs alone after all
 *    the others.
 * 4. A check that passed but read a file its record leaves out is red: the next change
 *    of that file would not run it.
 * 5. A row or an output that cannot be written stops the run: a verdict nobody can
 *    check is none.
 * ==============================================================================
 */

'use strict';

const { execFile } = require('node:child_process');
const { performance } = require('node:perf_hooks');
const { spawnPlan } = require('./command.cjs');
const { runPool } = require('./job_slots.cjs');
const { openJournal } = require('./journal.cjs');
const { markedLines, redLines, summaryLines } = require('./run_report.cjs');

// Node's own bound, written in every receipt.
const CAPTURE_BYTES = 1024 * 1024;

/** Milliseconds, to the microsecond. */
const rounded = (ms) => Math.round(ms * 1000) / 1000;

/**
 * Runs the process of a check to its end.
 * @param {{command: string, args: string[], shell: boolean}} plan What to start.
 * @param {object} options Its folder and environment.
 * @returns {Promise<{status: number|null, signal: string|null, errorCode: string|null, stdout: string, stderr: string}>}
 */
function launch({ command, args, shell }, options) {
	return new Promise((resolve) => {
		const child = execFile(
			command,
			args,
			{ ...options, shell, encoding: 'utf8', maxBuffer: CAPTURE_BYTES },
			(error, stdout, stderr) =>
				resolve({
					status: child.exitCode,
					signal: child.signalCode,
					// An exit has its number there, and a signal nothing.
					errorCode: typeof error?.code === 'string' ? error.code : null,
					isRefusedStart: false,
					stdout,
					stderr
				})
		);
		// A child that never reads its input may already have closed it.
		child.stdin.on('error', () => {});
		child.stdin.end();
	});
}

/** What a check that could not be started leaves. */
const refusedStart = (error) => ({
	status: null,
	signal: null,
	errorCode: error.code ?? null,
	isRefusedStart: true,
	stdout: '',
	stderr: error.stack
});

/**
 * Runs checks and tells their verdict.
 * @param {{id: string, ordinal: number, name: string, cmd: string, args: string[], repro: string, exclusive?: boolean}[]} checks
 *   What to run, in order.
 * @param {object} options
 * @param {string} options.root Folder every check starts in.
 * @param {string} options.folder Folder of this run alone, for its journal.
 * @param {number} options.jobs Checks at once; one keeps the order of the list.
 * @param {(check: object) => number} options.secondsOf Expected duration of a check.
 * @param {object} options.header What the journal tells of the run.
 * @param {{title: string, noun: string, advice?: string}} options.words
 * @param {{skipped: string, measured: string}} options.marks Lines always shown.
 * @param {{environment: Function, refusalOf: Function}|null} [options.guard] Watches
 *   what each check reads.
 * @param {(result: object) => void} [options.onRed] Told of a red before it is printed.
 * @param {(line: string) => void} [options.say] Where the lines go.
 * @returns {Promise<{isGreen: boolean, results: object[]}>}
 */
async function runChecks(checks, options) {
	const { folder, header, jobs, words, say = console.log } = options;
	const startedAt = performance.now();
	const journal = openJournal(folder, {
		...header,
		planned_count: checks.length,
		jobs,
		platform: process.platform,
		architecture: process.arch,
		node_version: process.version
	});
	for (const line of ['', words.title, '='.repeat(50), `Timing journal: ${journal.file}`, ''])
		say(line);
	const context = { ...options, say, journal, total: checks.length };
	const units = checks.map((check, index) => ({ check, ordinal: index + 1 }));
	const results = [];
	const run = async (unit) => results.push(await runOne(unit, context));
	if (jobs === 1) for (const unit of units) await run(unit);
	else await runTogether(units, run, options);
	const childMs = results.reduce((total, result) => total + result.durationMs, 0);
	journal.completed(results, rounded(performance.now() - startedAt), rounded(childMs));
	for (const line of summaryLines(results, words)) say(line);
	return { isGreen: results.every((result) => result.isGreen), results };
}

/** Runs units over the shared slots, then those that must be alone. */
async function runTogether(units, run, { jobs, secondsOf }) {
	const pooled = (isExclusive) =>
		units
			.filter(({ check }) => (check.exclusive === true) === isExclusive)
			.map((unit) => ({ seconds: secondsOf(unit.check), run: () => run(unit) }));
	await runPool(pooled(false), jobs);
	await runPool(pooled(true), 1);
}

/** Runs one check, and journals and prints how it ended. */
async function runOne({ check, ordinal }, context) {
	const { root, jobs, guard, journal, marks, say, total } = context;
	const place = `${ordinal}/${total}`;
	journal.started(check, ordinal);
	if (jobs === 1) say(`  RUNNING ${place} — ${check.name}`);
	const env = guard?.environment(check) ?? process.env;
	const startedAt = performance.now();
	const ended = await launchCheck(check, { cwd: root, env });
	const durationMs = rounded(performance.now() - startedAt);
	const hasPassed = ended.status === 0 && ended.errorCode === null;
	const refusal = hasPassed ? (guard?.refusalOf(check) ?? null) : null;
	const { skipped, measured } = markedLines(ended.stdout, marks);
	const result = {
		check,
		ordinal,
		...ended,
		durationMs,
		isGreen: hasPassed && refusal === null,
		skipped,
		stderr: refusal ?? ended.stderr
	};
	journal.ended(result);
	say(`  ${result.isGreen ? 'PASS' : 'FAIL'} ${place} — ${check.name}`);
	for (const line of [...skipped, ...measured]) say(`    ${line}`);
	say(`    duration: ${durationMs.toFixed(3)} ms (${place})`);
	if (!result.isGreen) tellRed(result, context);
	return result;
}

/** Starts a check; one that cannot start ends there. */
async function launchCheck(check, options) {
	try {
		return await launch(spawnPlan(check, process.execPath), options);
	} catch (error) {
		return refusedStart(error);
	}
}

/** Prints a red before another check starts, then keeps its whole output. */
function tellRed(result, { onRed, journal, say }) {
	onRed?.(result);
	for (const line of redLines(result)) say(line);
	say(`    Captured failure output: ${journal.keep(result, CAPTURE_BYTES)}`);
	say(
		`    Retained returned UTF-8 text or thrown spawn diagnostics only; maxBuffer=${CAPTURE_BYTES} bytes. Uncaptured or child-truncated output is unknown.`
	);
}

module.exports = { runChecks };
