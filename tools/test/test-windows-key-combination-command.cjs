// tools/test/test-windows-key-combination-command.cjs

/**
 * ==============================================================================
 * MODULE: Key Combination Probe Command Tests
 * DESCRIPTION:
 * Runs the supplemental Windows probe whole in a planted checkout: what it starts,
 * the evidence it leaves, each reason it refuses a run for, and that a child it
 * cannot end stops the next one.
 *
 * ROOT CAUSE ENCODED:
 * Only its receivers had controls: the command that starts the children, bounds
 * them and writes the verdict had never run outside a hosted Windows job.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { COHORTS, canRunProbe, runProbe } = require('./fixtures/windows-cohort-runtime.cjs');
const { digest } = require('./fixtures/windows-cohort-probe.cjs');

const MANDATORY = 'Not every genuine supplemental cohort passed';
const ISO = /^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/;
/** The errors of a run, without the « Error: » each starts with. */
const errorsOf = ({ result }) => result.errors.map((line) => line.replace(/Error: /g, ''));

function fails(done, errors) {
	assert.equal(done.status, 1, done.stderr);
	assert.equal(done.result.status, 'FAIL');
	assert.deepEqual(errorsOf(done), errors);
	assert.ok(done.stderr.includes(errors[0].replace(/^(ordered|loose): (?=\1)/, '')), done.stderr);
}

/** The receipt of one child that ended well. */
function childOf(done, mode, args, text) {
	const at = (kind) => path.join(done.output, `${mode}.${kind}.txt`);
	const [tap, stdout, stderr] = ['tap', 'stdout', 'stderr'].map(at);
	return {
		...{ mode, command: [done.ahk, ...args], tap, stdout, stderr },
		...{ attempted: true, started: true, disposed: true, timeout: false },
		...{ native_exit_code: 0, signal: null, tap_present: true, stdout_present: true },
		...{ stderr_present: true, tap_sha256: digest(`\uFEFF${text}`), stdout_sha256: digest(text) },
		...{ stderr_sha256: digest(''), canonical_framing: 'required-EF-BB-BF' },
		...{ stdout_equals_canonical: true, stderr_empty: true }
	};
}

const rowsOf = (names) =>
	[
		'# [boot] planted',
		`1..${names.length}`,
		...names.flatMap((name, at) => [
			`RUNNING ${at + 1}/${names.length} - ${name}`,
			`ok ${at + 1} - ${name}`,
			`# duration_ms ${at + 1} 1.5`
		]),
		`# ${names.length} passed, 0 failed.\n`
	].join('\n');

/** Takes the times and process ids out of a receipt, once each is one. */
function timeless({ started_at, ended_at, children, ...receipt }) {
	for (const time of [started_at, ended_at]) assert.match(time, ISO);
	return {
		...receipt,
		children: children.map(({ pid, ended_at: end, ...child }) => {
			assert.ok(pid > 0);
			assert.match(end, ISO);
			return child;
		})
	};
}

function aWholeRunIsReceived() {
	const done = runProbe();
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stderr, '');
	assert.equal(done.files['RESULT.json'], `${JSON.stringify(done.result, null, 2)}\n`);
	const runner = (at) => ['/ErrorStdOut', path.join(done.checkout, COHORTS[at].runner)];
	const started = [
		[...runner(0), '--only=pair', '--dry-run'],
		[...runner(0), '--only=pair'],
		runner(1)
	];
	assert.deepEqual(
		done.calls,
		started.map((args) => ({ args, cwd: done.checkout }))
	);
	const { cohorts, pac_before, pac_after, ...receipt } = timeless(done.result);
	assert.deepEqual(pac_before, pac_after);
	assert.equal(Object.keys(pac_before).length, 5);
	const manifests = cohorts.map(({ manifest }) => manifest);
	assert.deepEqual(
		manifests.map((one) => one.executed_count),
		[2, 1]
	);
	for (const [at, { id }] of COHORTS.entries())
		assert.equal(
			done.files[`${id}-execution-manifest.json`],
			`${JSON.stringify(manifests[at], null, 2)}\n`
		);
	assert.deepEqual(
		cohorts.map(({ manifest: _manifest, ...cohort }) => cohort),
		COHORTS.map(({ id, planned, expected_names }) => ({
			...{ id, planned, expected_names, status: 'PASS', errors: [] }
		}))
	);
	const dry = '# [boot] planted\n1..2\n# dry-run - skipping execution.\n';
	assert.deepEqual(receipt, {
		scope: 'supplemental-controlled-key-combination-two-cohorts',
		status: 'PASS',
		full_suite_qualified: false,
		budget_ms: 300000,
		children: [
			childOf(done, 'ordered-selection', started[0], dry),
			childOf(done, 'ordered-actual', started[1], rowsOf(['alpha', 'beta'])),
			childOf(done, 'loose-actual', started[2], rowsOf(['gamma']))
		],
		errors: [],
		cleanup_errors: [],
		output_directory: done.output,
		ahk: { path: done.ahk, file_version: '2.0.19', sha256: done.ahkSha },
		ci_environment: {
			repository: 'o/r',
			run_id: '42',
			attempt: '1',
			workflow: 'Windows',
			ref: 'refs/heads/x',
			head_sha: done.sha,
			authority: 'hosted environment; independent API receiving still required'
		},
		source_commit: done.sha,
		source_before: done.pins,
		native_pac_build_outcome: 'success',
		source_after: done.pins,
		source_commit_after: done.sha,
		native_children_retired: true
	});
	// Five minutes, less the half minute kept to see a killed child end.
	assert.deepEqual(done.timers, [270000, 270000, 270000]);
	// No shell between, no window, and nothing to read.
	const quiet = { shell: false, windowsHide: true, input: 'ignore' };
	assert.deepEqual(done.spawned, [quiet, quiet, quiet]);
}

/** Without the facts of a hosted Windows run nothing is started. */
function anotherHostOrRunIsRefused() {
	const early = 'Final Git source identity changed.';
	const refuses = (options, message, late = [early]) => {
		const done = runProbe(options);
		fails(done, [message]);
		assert.deepEqual(
			done.result.cleanup_errors,
			late.map((line) => `Error: ${line}`)
		);
		assert.deepEqual(done.calls, []);
		assert.deepEqual(done.result.children, []);
	};
	refuses({ platform: 'linux' }, 'This cohort requires the genuine Windows AHK SDK.');
	const usage = 'Usage: node run-windows-key-combination-cohorts.cjs <ahk.exe> <file-version>';
	for (const args of [['ahk'], ['ahk', '2.0', 'more']]) refuses({ args }, usage);
	refuses({ args: ['ahk', ' '] }, 'AHK executable FileVersion is unavailable.');
	refuses({ env: { GITHUB_ACTIONS: '1' } }, 'Actual hosted CI metadata is required.');
	for (const value of ['', '0', '1x', 'x1']) {
		refuses({ env: { GITHUB_RUN_ID: value } }, 'Actual CI run ID is missing.');
		refuses({ env: { GITHUB_RUN_ATTEMPT: value } }, 'Actual CI attempt is missing.');
	}
	for (const name of ['GITHUB_REPOSITORY', 'GITHUB_WORKFLOW', 'GITHUB_REF'])
		refuses({ env: { [name]: '' } }, 'Actual CI source/workflow metadata is missing.');
	const moved = 'Checkout HEAD differs from the actual CI SHA.';
	refuses({ env: { GITHUB_SHA: 'f'.repeat(40) } }, moved, []);
	const inputs = { source_sha256: { 'tests/all.ahk': 'x' } };
	refuses({ inputs }, 'Original source pins changed.', ['Final source pins changed.']);
	refuses(
		{ env: { ERGOPTI_WINDOWS_NATIVE_PAC_BUILD_OUTCOME: 'failure' } },
		'Original native PAC publisher did not succeed.',
		[]
	);
}

/** The evidence has a folder of its own, or none is written. */
function theEvidenceNeedsItsFolder() {
	for (const value of ['', 'relative']) {
		const done = runProbe({ env: { RUNNER_TEMP: value } });
		assert.equal(done.status, 1);
		assert.match(done.stderr, /^Error: RUNNER_TEMP must be absolute\./);
		assert.doesNotMatch(done.stderr, /Receipt failure/);
		assert.equal(done.result.status, 'FAIL');
		assert.equal(done.files, null);
	}
	const fs = require('node:fs');
	const used = runProbe({ before: ({ output }) => fs.mkdirSync(output) });
	assert.equal(used.status, 1);
	assert.match(used.stderr, /^Error: Refusing to reuse prior cohort evidence\./);
	assert.deepEqual(used.files, {});
	// A verdict that cannot be written is a failure, alone or beside another.
	const taken = { write: { 'RESULT.json': 'theirs' } };
	const alone = runProbe({ act: { 1: taken } });
	assert.equal(alone.status, 1);
	assert.match(alone.stderr, /^Error: EEXIST/);
	assert.equal(alone.files['RESULT.json'], 'theirs');
	assert.equal(alone.result.status, 'PASS');
	const beside = runProbe({ act: { 1: taken, 3: { exit: 4 } } });
	assert.match(
		beside.stderr,
		/^Error: loose: native process failed[^]*\nReceipt failure: Error: EEXIST/
	);
	const manifest = 'ordered-execution-manifest.json';
	const kept = runProbe({ act: { 2: { write: { [manifest]: 'theirs' } } } });
	assert.match(errorsOf(kept)[0], /^ordered: EEXIST/);
	assert.equal(kept.files[manifest], 'theirs');
	const mute = runProbe({ print: true });
	assert.equal(mute.status, 1);
	assert.match(mute.stderr, /^Error: print refused/);
}

/** A cohort that fails is named, the other still runs, and the run is red. */
function aFailedCohortLeavesTheOther() {
	const native = 'native process failed; actual partial manifest retained';
	const one = runProbe({ act: { 2: { exit: 3 } } });
	fails(one, [`ordered: ordered: ${native}`, MANDATORY]);
	assert.deepEqual(
		one.result.cohorts.map(({ status, errors }) => [status, errors]),
		[
			['FAIL', [`Error: ordered: ${native}`]],
			['PASS', []]
		]
	);
	assert.equal(one.result.children[1].native_exit_code, 3);
	assert.equal(one.calls.length, 3);
	const both = runProbe({ act: { 1: { exit: 3 }, 2: { silent: true } } });
	fails(both, [
		'ordered: ordered: native dry selection failed',
		'loose: loose-actual: missing complete output receipts',
		MANDATORY
	]);
	assert.equal(both.result.children[1].tap_present, false);
	assert.ok(!('tap_sha256' in both.result.children[1]));
	assert.match(both.stderr, /^Error: ordered: native dry/, 'the first failure is the one told');
	const counted = runProbe({ inputs: { expected_children: 4 } });
	fails(counted, ['Incomplete four-child controlled selection/execution accounting']);
}

/** A program that never starts leaves a receipt that says so. */
function aChildThatNeverStarts() {
	const fs = require('node:fs');
	const done = runProbe({ before: ({ at }) => fs.chmodSync(at('ahk'), 0o644) });
	assert.equal(done.status, 1);
	assert.match(errorsOf(done)[0], /^ordered: spawn .*EACCES$/);
	const [first, second] = done.result.children;
	assert.deepEqual([first.attempted, first.started], [true, false]);
	assert.equal(second.mode, 'loose-actual', 'nothing runs that could overlap');
	assert.equal(done.result.native_children_retired, true);
	for (const [kind, opened] of [
		['stdout', false],
		['stderr', false]
	]) {
		const taken = runProbe({ act: { 1: { write: { [`ordered-actual.${kind}.txt`]: 'theirs' } } } });
		assert.match(errorsOf(taken)[0], /^ordered: EEXIST/);
		assert.equal(taken.result.children[1].attempted, opened);
		assert.equal(taken.files[`ordered-actual.${kind}.txt`], 'theirs');
		assert.deepEqual(taken.result.cleanup_errors, []);
	}
	const closing = runProbe({ close: true });
	assert.equal(closing.status, 1);
	assert.deepEqual(closing.result.errors, []);
	assert.deepEqual(closing.result.cleanup_errors, Array(6).fill('Error: close refused'));
}

/** A child over its time is killed; one that outlives it stops the run. */
function aChildIsBounded() {
	const scale = 1 / 200;
	const killed = runProbe({ scale, act: { 1: { sleep: 20000 } } });
	const [first] = killed.result.children;
	assert.deepEqual(
		[first.timeout, first.kill_acknowledged, first.disposed, first.signal, first.native_exit_code],
		[true, true, true, 'SIGKILL', null]
	);
	assert.deepEqual(killed.timers.slice(0, 2), [270000, 30000]);
	assert.equal(errorsOf(killed)[0], 'ordered: ordered-selection: missing complete output receipts');
	assert.equal(killed.result.cohorts[1].status, 'PASS');
	for (const kill of ['refuse', 'throw']) {
		const lasting = runProbe({ scale, kill, act: { 1: { sleep: 6000 } } });
		fails(lasting, [
			'ordered: ordered-selection: native exit not acknowledged after timeout',
			'loose: Prior native child has no actual exit receipt; refusing overlap',
			MANDATORY
		]);
		const [child] = lasting.result.children;
		assert.equal(child.disposed, false);
		assert.equal(child.kill_acknowledged, kill === 'refuse' ? false : undefined);
		assert.equal(child.kill_error, kill === 'throw' ? 'Error: kill refused SIGKILL' : undefined);
		assert.equal(lasting.result.native_children_retired, false);
	}
}

/** The bound of a child ends with it: the ones after it have their own. */
function anEndedChildIsNoLongerBounded() {
	const slow = { sleep: 1800 };
	const done = runProbe({ scale: 1 / 90, act: { 2: slow, 3: slow } });
	assert.equal(done.status, 0, done.stderr);
	assert.ok(done.result.children.every(({ timeout }) => !timeout));
}

/** The time of the whole run is spent once: nothing starts after it. */
function theBudgetIsShared() {
	const late = (call) => ({ act: { [call]: { clock: '270000' } } });
	fails(runProbe(late(1)), [
		'ordered: ordered: budget exhausted after dry selection',
		'loose: loose: supplemental budget exhausted before allocation',
		MANDATORY
	]);
	fails(runProbe(late(2)), [
		'loose: loose: supplemental budget exhausted before allocation',
		MANDATORY
	]);
	const less = runProbe({ act: { 1: { clock: '100000' } } });
	assert.equal(less.status, 0, less.stderr);
	assert.deepEqual(less.timers, [270000, 170000, 170000]);
	const last = runProbe({ act: { 1: { clock: '269999' }, 2: { sleep: 20000 } } });
	assert.deepEqual(last.timers.slice(0, 3), [270000, 1, 30000], 'the last millisecond counts');
	assert.equal(last.result.children[1].timeout, true);
}

/** What the run was started on is still there when it ends. */
function theSourcesHoldToTheEnd() {
	const changes = (act, message) => {
		const done = runProbe({ act: { 3: act } });
		assert.equal(done.status, 1);
		assert.equal(done.result.status, 'FAIL');
		assert.deepEqual(done.result.errors, []);
		assert.deepEqual(done.result.cleanup_errors, [`Error: ${message}`]);
	};
	changes({ checkout: { [COHORTS[0].runner]: 'x' } }, 'Final source pins changed.');
	const commit = ['-c', 'user.name=t', '-c', 'user.email=t@t.invalid', 'commit', '-q'];
	changes(
		{ git: [...commit, '--allow-empty', '--no-gpg-sign', '-m', 'moved'] },
		'Final Git source identity changed.'
	);
	const { vendor, build, artifact } = runProbe().pac;
	const receipt = JSON.stringify({ ...artifact, more: 1 });
	changes(
		{
			checkout: { [`${vendor}.json`]: receipt, [`${build}artifact_receipt.json`]: receipt }
		},
		'Final published PAC images/receipts changed.'
	);
}

if (canRunProbe) {
	aWholeRunIsReceived();
	anotherHostOrRunIsRefused();
	theEvidenceNeedsItsFolder();
	aFailedCohortLeavesTheOther();
	aChildThatNeverStarts();
	aChildIsBounded();
	anEndedChildIsNoLongerBounded();
	theBudgetIsShared();
	theSourcesHoldToTheEnd();
	console.log('PASS key combination probe: the whole command and what it refuses');
} else console.log('SKIP key combination probe command: its planted runtime is a POSIX program');
