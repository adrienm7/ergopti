// tools/test/run-js-suite.cjs

/**
 * ==============================================================================
 * MODULE: JS Validation Suite Runner
 * DESCRIPTION:
 * Single local entry point for the JavaScript/Node validation layer of CI. It
 * runs the same checks the GitHub "Validate ·" jobs run, in one command, and
 * prints a legible pass/fail summary so a contributor can reproduce and read a
 * CI failure without scrolling a multi-megabyte log or guessing which of a dozen
 * npm scripts maps to the red check.
 *
 * FEATURES & RATIONALE:
 * 1. One command: "npm run test:js" == the CI JS validation, so local and CI
 *    outcomes match. Pass --full to also run the slow property + mutation tests.
 * 2. Legible failures: each failing check prints the exact command to re-run it
 *    in isolation plus bounded opening and closing output and process status.
 * 3. Fail-fast aggregate: exits non-zero if any check fails, with a one-line
 *    summary CI annotators can surface.
 * 4. --jobs=<n> (or auto, the host's cores) runs the checks over one shared
 *    queue, longest first (unit-durations.json), under one timing journal.
 *    Fixed round-robin shares left two runners idle while the third ended with
 *    the slow checks. Each check prints its whole receipt when it ends, so
 *    receipts never interleave. A check that plants files in the real tree
 *    ("exclusive" in its suite.json entry) runs alone after all the others:
 *    one of them once listed such a file and found it gone.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();
// A check that runs Python must not write caches into the source folders that
// another one copies or lists at the same time.
process.env.PYTHONDONTWRITEBYTECODE = '1';

const { execFile, spawnSync } = require('child_process');
const path = require('path');
const fs = require('node:fs');
const os = require('node:os');
const { performance } = require('node:perf_hooks');
const { loadInventory, selectFeature, selectChecks } = require('./lib/js-feature-inventory.cjs');
const { spawnPlan } = require('./lib/js-suite-spawn.cjs');
const { SKIP_PREFIX } = require('./lib/host-capabilities.cjs');
const { MEASURED_PREFIX } = require('./lib/bound-measurements.cjs');
const { requireCiEquivalentHost } = require('./lib/host-toolchain.cjs');
const { hostJobs, runPool } = require('./lib/job-slots.cjs');
const { expectedSeconds } = require('./lib/unit-durations.cjs');
const { createReadGuard } = require('./lib/read-guard.cjs');

const ROOT = path.resolve(__dirname, '..', '..');
let FULL = false;
let FEATURE = null;
let LIST_FEATURES = false;
// --checks=<id,id,...> runs an exact subset (verify-change runs a changed
// feature's checks this way); --always runs the inventory's "always": true
// cross-cutting checks that verify-change selects for every change.
let CHECK_IDS = null;
// --only=<id,id,...> beside --feature runs those checks of the lot alone: what a
// CI lot runs when the change impact plan narrows it.
let ONLY = null;
// --jobs=<n|auto> runs the checks over n concurrent workers. A feature lot, what
// each CI runner executes, uses the host's cores unless told otherwise.
let JOBS = null;
const arguments_ = process.argv.slice(2);
for (let index = 0; index < arguments_.length; index++) {
	const argument = arguments_[index];
	if (argument === '--full' && !FULL) FULL = true;
	else if (argument === '--list-features' && !LIST_FEATURES) LIST_FEATURES = true;
	else if ((argument === '--feature' || argument.startsWith('--feature=')) && FEATURE === null) {
		FEATURE = argument === '--feature' ? arguments_[++index] : argument.slice('--feature='.length);
		if (typeof FEATURE !== 'string' || FEATURE.length === 0)
			throw new Error('A nonempty --feature selector is required.');
	} else if (argument.startsWith('--jobs=') && JOBS === null) {
		const value = argument.slice('--jobs='.length);
		JOBS = value === 'auto' ? hostJobs() : Number(value);
		if (!Number.isSafeInteger(JOBS) || JOBS < 1)
			throw new Error('--jobs requires a positive integer or auto.');
	} else if (argument === '--always' && CHECK_IDS === null) {
		CHECK_IDS = 'always';
	} else if (argument.startsWith('--only=') && ONLY === null) {
		ONLY = argument.slice('--only='.length).split(',');
		if (ONLY.some((id) => id === ''))
			throw new Error('--only requires a comma-separated list of check ids.');
	} else if (argument.startsWith('--checks=') && CHECK_IDS === null) {
		CHECK_IDS = argument.slice('--checks='.length).split(',');
		if (CHECK_IDS.some((id) => id.length === 0))
			throw new Error('--checks requires a comma-separated list of check ids.');
	} else throw new Error(`Unknown or duplicate JS suite argument: ${argument}`);
}
if ([FULL, FEATURE !== null, LIST_FEATURES, CHECK_IDS !== null].filter(Boolean).length > 1)
	throw new Error(
		'--feature, --checks, --always, --list-features and --full are mutually exclusive.'
	);

if (ONLY !== null && FEATURE === null) throw new Error('--only narrows a --feature lot.');
if (FULL && JOBS !== null) throw new Error('--full runs its checks one after another.');
if (JOBS === null) JOBS = FEATURE === null ? 1 : hostJobs();

/** The lot's checks --only names, refusing one the lot does not hold here. */
function narrowed(checks) {
	if (ONLY === null) return checks;
	const held = new Set(checks.map((check) => check.id));
	const foreign = ONLY.filter((id) => !held.has(id));
	if (foreign.length > 0)
		throw new Error('--only names checks this lot does not hold: ' + foreign.join(', '));
	return checks.filter((check) => ONLY.includes(check.id));
}

const inventory = loadInventory(ROOT);
const CHECKS =
	CHECK_IDS === null
		? narrowed(selectFeature(inventory, FEATURE, process.platform))
		: selectChecks(
				inventory,
				CHECK_IDS === 'always'
					? inventory.checks.filter((check) => check.always === true).map((check) => check.id)
					: CHECK_IDS,
				process.platform
			);
// The checks asked for by name that only another system runs: said, never passed.
const LEFT_OUT = inventory.checks.filter(
	({ id }) => CHECK_IDS?.includes(id) && !CHECKS.some((check) => check.id === id)
);
if (LIST_FEATURES) {
	console.log(
		JSON.stringify({
			features: inventory.features,
			inventory_sha256: inventory.digest,
			platform: process.platform,
			planned_count: CHECKS.length
		})
	);
	process.exit(0);
}

requireCiEquivalentHost('test:js');

runSuite();

/**
 * Runs the selected checks, one after another or over JOBS workers, and exits
 * with the aggregate verdict.
 */
function runSuite() {
	const SLOW_CHECKS = [
		{
			name: 'property-based tests (fast-check)',
			cmd: 'npm',
			args: ['run', '--silent', 'test:properties'],
			repro: 'npm run test:properties'
		},
		{
			name: 'mutation tests (Stryker)',
			cmd: 'npm',
			args: ['run', '--silent', 'test:mutation'],
			repro: 'npm run test:mutation'
		}
	];

	const checks = FULL
		? [
				...CHECKS,
				...SLOW_CHECKS.map((check, index) => ({
					...check,
					id: index === 0 ? 'slow-properties' : 'slow-mutation',
					ordinal: inventory.checks.length + index + 1
				}))
			]
		: CHECKS;
	const startedAt = performance.now();
	const timingDirectory = fs.mkdtempSync(
		path.join(process.env.RUNNER_TEMP || os.tmpdir(), 'ergopti-js-suite-')
	);
	const timingPath = path.join(timingDirectory, 'timings.ndjson');
	const readGuard = createReadGuard(timingDirectory);
	const environmentOf = (check) => readGuard?.environment(check) ?? process.env;
	const milliseconds = (value) => Math.round(value * 1000) / 1000;
	// Keep spawnSync's existing default bound explicit in each captured-output receipt.
	const MAX_CAPTURE_BYTES = 1024 * 1024;

	/** Append before proceeding so interruption retains completed work and the active check. */
	function recordTiming(record) {
		fs.appendFileSync(timingPath, JSON.stringify(record) + '\n', { encoding: 'utf8', mode: 0o600 });
	}

	recordTiming({
		type: 'suite',
		schema_version: 1,
		suite: 'js',
		mode: FULL ? 'full' : CHECK_IDS !== null ? 'checks' : FEATURE === null ? 'default' : 'feature',
		feature: FEATURE,
		inventory_sha256: inventory.digest,
		planned_count: checks.length,
		jobs: JOBS,
		platform: process.platform,
		architecture: process.arch,
		node_version: process.version,
		// This identifies a CI invocation, not a claim that a local working tree is clean.
		ci_source_sha: /^[a-f0-9]{40}$/.test(process.env.GITHUB_SHA || '')
			? process.env.GITHUB_SHA
			: null,
		ci_run_id: /^[1-9][0-9]*$/.test(process.env.GITHUB_RUN_ID || '')
			? process.env.GITHUB_RUN_ID
			: null,
		ci_run_attempt: /^[1-9][0-9]*$/.test(process.env.GITHUB_RUN_ATTEMPT || '')
			? process.env.GITHUB_RUN_ATTEMPT
			: null
	});

	console.log('\nErgopti+ JS validation suite' + (FULL ? ' (full)' : '') + '\n' + '='.repeat(50));
	console.log(`Timing journal: ${timingPath}\n`);
	for (const check of LEFT_OUT)
		console.log(
			`  NOT EXECUTED on this host — ${check.name} (runs on ${check.platforms.join(', ')})`
		);

	const results = [];
	if (JOBS > 1) {
		const units = checks.map((check, index) => ({
			exclusive: check.exclusive === true,
			seconds: expectedSeconds('js', check.id),
			run: () => runConcurrently(check, index + 1)
		}));
		const pool = (exclusive, jobs) =>
			runPool(
				units.filter((unit) => unit.exclusive === exclusive),
				jobs
			);
		pool(false, JOBS)
			.then(() => pool(true, 1))
			.then(conclude, (error) => {
				console.error(error);
				process.exit(1);
			});
		return;
	}
	for (const check of checks) {
		const ordinal = results.length + 1;
		recordStart(check, ordinal);
		console.log(`  RUNNING ${ordinal}/${checks.length} — ${check.name}`);
		const checkStartedAt = performance.now();
		let r;
		try {
			const plan = spawnPlan(check, process.execPath);
			r = spawnSync(plan.command, plan.args, {
				cwd: ROOT,
				env: environmentOf(check),
				encoding: 'utf8',
				maxBuffer: MAX_CAPTURE_BYTES,
				shell: plan.shell
			});
		} catch (error) {
			r = { status: null, error, spawnThrew: true, stderr: error?.stack || String(error) };
		}
		settle(check, ordinal, r, milliseconds(performance.now() - checkStartedAt));
	}
	conclude();

	/** Journals a check that is about to run. */
	function recordStart(check, ordinal) {
		recordTiming({
			type: 'start',
			ordinal,
			check_id: check.id,
			global_ordinal: check.ordinal,
			name: check.name
		});
	}

	/**
	 * Runs one check beside others, with the capture bound and the empty stdin
	 * of the sequential run, and reports it once it has ended.
	 * @param {object} check Inventory check.
	 * @param {number} ordinal Its place in the plan.
	 * @returns {Promise<void>}
	 */
	function runConcurrently(check, ordinal) {
		recordStart(check, ordinal);
		const checkStartedAt = performance.now();
		return new Promise((resolve) => {
			const done = (r) => {
				settle(check, ordinal, r, milliseconds(performance.now() - checkStartedAt));
				resolve();
			};
			try {
				const plan = spawnPlan(check, process.execPath);
				const child = execFile(
					plan.command,
					plan.args,
					{
						cwd: ROOT,
						env: environmentOf(check),
						encoding: 'utf8',
						maxBuffer: MAX_CAPTURE_BYTES,
						shell: plan.shell
					},
					(error, stdout, stderr) => {
						const exited = !error || (Number.isInteger(error.code) && !error.signal);
						done({
							status: child.exitCode,
							signal: child.signalCode,
							...(exited ? {} : { error }),
							stdout,
							stderr
						});
					}
				);
				// A child that never reads its input may already have closed it.
				child.stdin.on('error', () => {});
				child.stdin.end();
			} catch (error) {
				done({ status: null, error, spawnThrew: true, stderr: error?.stack || String(error) });
			}
		});
	}

	/**
	 * Prints the lines of a check's output that must reach the log even when it
	 * passes, and returns those naming a case that did not run.
	 */
	function printMarkedLines(stdout) {
		const lines = String(stdout || '').split(/\r?\n/);
		// A local host may lack a capability a case needs; name it so a PASS here
		// never reads as having executed that case.
		const notExecuted = lines.filter((line) => line.startsWith(SKIP_PREFIX));
		// A value measured against a bound reaches the CI log only through here:
		// the bound is set from what the hosted runners measure.
		const measured = lines.filter((line) => line.startsWith(MEASURED_PREFIX));
		for (const line of [...notExecuted, ...measured]) console.log(`    ${line}`);
		return notExecuted;
	}

	/** Journals and prints the outcome of one check. */
	function settle(check, ordinal, r, durationMs) {
		const passed = r.status === 0 && !r.error && !r.signal;
		const refusal = passed ? (readGuard?.refusalOf(check) ?? null) : null;
		const ok = passed && refusal === null;
		recordTiming({
			type: 'result',
			ordinal,
			check_id: check.id,
			global_ordinal: check.ordinal,
			name: check.name,
			reproduce: check.repro,
			status: ok ? 'PASS' : 'FAIL',
			exit_code: r.status ?? null,
			signal: r.signal ?? null,
			error_code: r.error?.code ?? null,
			duration_ms: durationMs
		});
		console.log(`  ${ok ? 'PASS' : 'FAIL'} ${ordinal}/${checks.length} — ${check.name}`);
		const notExecuted = printMarkedLines(r.stdout);
		console.log(`    duration: ${durationMs.toFixed(3)} ms (${ordinal}/${checks.length})`);
		const result = {
			...check,
			ok,
			durationMs,
			status: r.status,
			signal: r.signal,
			errorCode: r.error?.code,
			spawnError: Boolean(r.error),
			spawnThrew: r.spawnThrew === true,
			notExecuted,
			stdout: r.stdout || '',
			stderr: refusal ?? (r.stderr || '')
		};
		results.push(result);
		if (!ok) reportFailure(result, ordinal);
	}

	/** Prints the suite's verdict and exits with it. */
	function conclude() {
		// A check that vanished between the plan and the results is never a pass.
		if (results.length !== checks.length)
			throw new Error(`${results.length} of ${checks.length} planned checks have a result.`);
		const failed = results.filter((r) => !r.ok);
		const notExecuted = results.filter((r) => r.notExecuted.length > 0);
		recordTiming({
			type: 'complete',
			executed_count: results.length,
			passed: results.length - failed.length,
			failed: failed.length,
			child_duration_ms: milliseconds(
				results.reduce((total, result) => total + result.durationMs, 0)
			),
			duration_ms: milliseconds(performance.now() - startedAt)
		});

		console.log('\nSlowest JS checks (child wall time):');
		for (const result of [...results].sort((a, b) => b.durationMs - a.durationMs).slice(0, 10)) {
			console.log(`  ${result.durationMs.toFixed(3)} ms — ${result.name}`);
			console.log(`    reproduce: ${result.repro}`);
		}

		console.log('\n' + '-'.repeat(50));
		if (notExecuted.length > 0) {
			const cases = notExecuted.reduce((total, r) => total + r.notExecuted.length, 0);
			console.log(
				`${cases} case(s) in ${notExecuted.length} check(s) were NOT EXECUTED on this host:`
			);
			for (const r of notExecuted) console.log(`  - ${r.name} (${r.repro})`);
			console.log('');
		}
		if (results.length === 0) {
			console.log('No JS check ran on this host.\n');
			process.exit(0);
		}
		if (failed.length === 0) {
			console.log(`✅  All ${results.length} JS check(s) passed.`);
			if (!FULL)
				console.log('   (run "npm run test:js -- --full" to also run property + mutation tests)');
			console.log('');
			process.exit(0);
		}

		console.log(`❌  ${failed.length}/${results.length} JS check(s) FAILED:\n`);
		for (const f of failed) {
			console.log(`  ✗ ${f.name}`);
			console.log(`    reproduce: ${f.repro}`);
		}
		process.exit(1);
	}

	/** Report the bounded failure before starting another potentially slow check. */
	function reportFailure(f, ordinal) {
		if (process.env?.GITHUB_ACTIONS === 'true') {
			// Check names remain available through the API when archived log access
			// fails. Never copy command output, URLs or native receipts here.
			const name = f.name.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
			console.log(`::error title=Shared validation check failed::${name}`);
		}
		console.log(`  ✗ ${f.name}`);
		console.log(`    reproduce: ${f.repro}`);
		console.log(
			`    process: status=${f.status ?? 'none'} signal=${f.signal ?? 'none'} error=${f.errorCode ?? 'none'}`
		);
		// Stack tails often omit the actual error. Keep both ends without dumping
		// unbounded fixture output or silently hiding that a middle was removed.
		// Summarize streams separately: verbose stdout must not hide stderr's head.
		for (const stream of ['stdout', 'stderr']) {
			if (!f[stream].trim()) continue;
			const lines = f[stream].trim().split(/\r?\n/);
			const edgeLines = 12;
			const excerpt =
				lines.length <= edgeLines * 2
					? lines
					: [
							...lines.slice(0, edgeLines),
							`... ${lines.length - edgeLines * 2} lines omitted ...`,
							...lines.slice(-edgeLines)
						];
			console.log(`    ${stream}:\n    ` + excerpt.join('\n    ') + '\n');
		}
		retainFailure(f, ordinal);
	}

	/** Preserve returned text separately from the strict timing schema and bounded console preview. */
	function retainFailure(f, ordinal) {
		const directory = path.join(timingDirectory, 'failures', f.id);
		fs.mkdirSync(directory, { recursive: true, mode: 0o700 });
		const streams = {};
		for (const stream of ['stdout', 'stderr']) {
			const file = stream + '.txt';
			const destination = path.join(directory, file);
			fs.writeFileSync(destination, f[stream], { encoding: 'utf8', flag: 'wx', mode: 0o600 });
			streams[stream] = { file, captured_utf8_bytes: fs.statSync(destination).size };
		}
		// Publish metadata last: a failed write must not advertise a complete retained capture.
		const receipt = {
			schema_version: 1,
			ordinal,
			check_id: f.id,
			global_ordinal: f.ordinal,
			name: f.name,
			reproduce: f.repro,
			status: 'FAIL',
			exit_code: f.status ?? null,
			signal: f.signal ?? null,
			error_code: f.errorCode ?? null,
			capture: {
				encoding: 'utf8',
				max_buffer_bytes: MAX_CAPTURE_BYTES,
				spawn_error: f.spawnError,
				spawn_threw: f.spawnThrew,
				child_output_completeness: 'unknown',
				...streams
			}
		};
		fs.writeFileSync(path.join(directory, 'receipt.json'), JSON.stringify(receipt) + '\n', {
			encoding: 'utf8',
			flag: 'wx',
			mode: 0o600
		});
		console.log('    Captured failure output: ' + directory);
		console.log(
			'    Retained returned UTF-8 text or thrown spawn diagnostics only; maxBuffer=' +
				MAX_CAPTURE_BYTES +
				' bytes. Uncaptured or child-truncated output is unknown.'
		);
	}
}
