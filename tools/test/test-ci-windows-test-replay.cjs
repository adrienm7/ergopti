// tools/test/test-ci-windows-test-replay.cjs

/**
 * ==============================================================================
 * MODULE: Windows Test Replay Tests
 * DESCRIPTION:
 * Holds the replay of a native AHK selection: what it accepts as a selection, a
 * receipt and a failure report, and a whole replay with a stand-in runtime. The
 * replay workflow runs this through the tool's --self-test option.
 *
 * ROOT CAUSE ENCODED:
 * The checks lived inside the tool, never ran the replay itself, and could not
 * be seen to fail when a refusal was removed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

// The stand-in runtime is answered in place of a process; every other command runs.
const spawn = childProcess.spawnSync;
let runtime = null;
const answered = (command, args, options) =>
	runtime && command === runtime.path
		? runtime.answer(args, options)
		: spawn(command, args, options);
childProcess.spawnSync = answered;
const {
	failureDiagnostic,
	failureManifest,
	invocation,
	main,
	nativeChild,
	numericObservations,
	parsePlan,
	reportFailure,
	selectTests,
	validateExecution
} = require('../ci/windows-test-replay.cjs');
childProcess.spawnSync = spawn;
const repoPaths = require('../lib/repo-paths.cjs');

const tap = (names) =>
	`1..${names.length}\n${names.map((name, index) => `RUNNING ${index + 1}/${names.length} - ${name}\nok ${index + 1} - ${name}\n# duration_ms ${index + 1} 0.125\n`).join('')}# ${names.length} passed, 0 failed.\n`;
const SELECTION = {
	expected_count: 2,
	filters: [
		{ contains: '(one)', expected_count: 1 },
		{ contains: '(two)', expected_count: 1 }
	]
};

function aSelectionIsExact() {
	const plan = parsePlan('core\tunit/a.ahk\tAlpha (one)\ncore\tunit/b.ahk\tBeta (two)\n');
	const selection = SELECTION;
	assert.deepEqual(selectTests(plan, selection), ['Alpha (one)', 'Beta (two)']);
	for (const selected of [true, false])
		assert.deepEqual(selectTests(plan, { ...selection, native_proxy_relay_owner_e2e: selected }), [
			'Alpha (one)',
			'Beta (two)'
		]);
	for (const invalid of ['true', 'false', 0, 1, null, {}, []])
		assert.throws(() => selectTests(plan, { ...selection, native_proxy_relay_owner_e2e: invalid }));
	for (const selected of [true, false])
		assert.deepEqual(selectTests(plan, { ...selection, native_http_client_e2e: selected }), [
			'Alpha (one)',
			'Beta (two)'
		]);
	for (const invalid of ['true', 1, null])
		assert.throws(() => selectTests(plan, { ...selection, native_http_client_e2e: invalid }));
	for (const selected of [true, false])
		assert.deepEqual(selectTests(plan, { ...selection, native_hotstring_e2e: selected }), [
			'Alpha (one)',
			'Beta (two)'
		]);
	for (const invalid of ['false', 0, null])
		assert.throws(() => selectTests(plan, { ...selection, native_hotstring_e2e: invalid }));
	assert.deepEqual(
		selectTests([...plan, ...parsePlan('core\ta\tUnselected\ncore\tb\tunselected\n')], selection),
		['Alpha (one)', 'Beta (two)']
	);
	for (const filters of [
		[selection.filters[0], selection.filters[0]],
		[{ contains: 'unknown', expected_count: 1 }],
		[
			{ contains: 'Alpha', expected_count: 1 },
			{ contains: '(one)', expected_count: 1 }
		]
	])
		assert.throws(() => selectTests(plan, { ...selection, filters }));
	assert.throws(() =>
		selectTests(parsePlan('core\ta\tAlpha\ncore\tb\talpha\n'), {
			expected_count: 2,
			filters: [{ contains: 'alpha', expected_count: 2 }]
		})
	);
}

function anExecutionIsItsPlanInOrder() {
	validateExecution(tap(['Alpha', 'Beta']), ['Alpha', 'Beta']);
	validateExecution(tap(['Beta', 'Alpha']), ['Beta', 'Alpha']);
	const lines = tap(['Alpha', 'Beta']).split('\n');
	const reordered = [lines[0], ...lines.slice(4, 7), ...lines.slice(1, 4), ...lines.slice(7)].join(
		'\n'
	);
	for (const [source, expected] of [
		[tap(['Alpha']), ['Beta']],
		[tap(['Alpha', 'Beta']), ['Beta', 'Alpha']],
		[
			tap(['Alpha'])
				.replace('ok 1', 'not ok 1')
				.replace('# 1 passed, 0 failed.', '# 0 passed, 1 failed.'),
			['Alpha']
		],
		['1..1\nRUNNING 1/1 - Alpha\n', ['Alpha']],
		[tap(['Alpha']).replace('1..1', '1..2'), ['Alpha']],
		[tap(['Alpha']).replace(/^# duration_ms.*\n/gm, ''), ['Alpha']],
		[`# dry-run - skipping execution.\n${tap(['Alpha'])}`, ['Alpha']],
		[reordered, ['Alpha', 'Beta']]
	])
		assert.throws(() => validateExecution(source, expected));
}

function onlyNumericObservationsAreRead() {
	const observed = 'sample input_bytes=65536 encoded_units=2147562052';
	assert.deepEqual(numericObservations(`# OBSERVATION ${observed}\r\n`), {
		records: [observed],
		omitted: 0
	});
	assert.deepEqual(
		numericObservations(
			[
				'# unrelated comment',
				'# OBSERVATION sample units=secret',
				'# OBSERVATION sample units=-1',
				'# OBSERVATION sample units=1\u001b[31m',
				`# OBSERVATION sample units=${'1'.repeat(21)}`,
				`# OBSERVATION sample${(' ' + 'k'.repeat(64) + '=1').repeat(16)}`
			].join('\n')
		),
		{ records: [], omitted: 0 }
	);
	const crowdedObservations = numericObservations(`# OBSERVATION ${observed}\n`.repeat(20));
	assert.equal(crowdedObservations.records.length, 16);
	assert.equal(crowdedObservations.omitted, 4);
}

function aFailureIsDiagnosedInBounds(directory) {
	const diagnosticFile = path.join(directory, 'diagnostic.txt');
	const diagnosticText = '::error::inert\n\u001b[31m' + 'x'.repeat(40000) + 'final assertion';
	fs.writeFileSync(diagnosticFile, diagnosticText);
	const diagnostic = failureDiagnostic(diagnosticFile);
	assert.equal(diagnostic.bytes, Buffer.byteLength(diagnosticText));
	assert.equal(diagnostic.omitted_bytes, diagnostic.bytes - 16384);
	assert.equal(diagnostic.head, diagnosticText.slice(0, 8192));
	assert.equal(diagnostic.tail, diagnosticText.slice(-8192));
	assert(!/[\n\r\u001b]/.test(JSON.stringify(diagnostic)));
	for (const text of ['', 'short receipt', 'a'.repeat(10000)]) {
		fs.writeFileSync(diagnosticFile, text);
		const complete = failureDiagnostic(diagnosticFile);
		assert.equal(complete.omitted_bytes, 0);
		assert.equal(complete.head + complete.tail, text);
	}
	const failedTap = tap(['Alpha', 'Beta'])
		.replace('ok 1', 'not ok 1')
		.replace('# 2 passed, 0 failed.', '# 1 passed, 1 failed.');
	fs.writeFileSync(diagnosticFile, failedTap);
	const failedManifest = failureManifest(diagnosticFile);
	assert.equal(failedManifest.complete, true);
	assert.deepEqual(
		failedManifest.executed.map(({ name, status }) => [name, status]),
		[
			['Alpha', 'not ok'],
			['Beta', 'ok']
		]
	);
	fs.truncateSync(diagnosticFile, 16 * 1024 * 1024 + 1);
	assert.equal(failureManifest(diagnosticFile).skipped, 'TAP exceeds diagnostic parse budget');
}

async function anInvocationNeedsItsOwnReceipt(directory) {
	const fake = (mode) => async (_, args, context) => {
		fs.writeFileSync(context.stdout, '');
		fs.writeFileSync(context.stderr, '');
		if (mode !== 'missing') fs.writeFileSync(context.tap, tap(['Alpha']));
		if (mode === 'stale') fs.utimesSync(context.tap, 1, 1);
		return {
			native_exit_code: mode === 'exit' ? 1 : 0,
			timeout: mode === 'timeout',
			signal: null
		};
	};
	for (const mode of ['missing', 'stale', 'exit', 'timeout'])
		await assert.rejects(invocation(directory, mode, 'fake-ahk', [], 1000, [], fake(mode)));
	await invocation(directory, 'accepted', 'fake-ahk', [], 1000, [], fake('accepted'));
	await assert.rejects(
		invocation(directory, 'accepted', 'fake-ahk', [], 1000, [], fake('accepted'))
	);
	const context = {
		stdout: path.join(directory, 'node.stdout'),
		stderr: path.join(directory, 'node.stderr'),
		tap: path.join(directory, 'node.tap'),
		timeout_ms: 5000
	};
	const result = await nativeChild(
		process.execPath,
		['-e', 'process.stdout.write("native child receipt")'],
		context
	);
	assert.equal(result.native_exit_code, 0);
	assert.equal(fs.readFileSync(context.stdout, 'utf8'), 'native child receipt');
}

/** Runs an action and returns the lines it printed. */
async function printed(action) {
	const lines = [];
	const log = console.log;
	console.log = (line) => lines.push(line);
	try {
		await action();
	} finally {
		console.log = log;
	}
	return lines;
}

async function aFailureReportIsBounded(directory) {
	const names = Array.from({ length: 515 }, (_, index) => `case ${index + 1}`);
	const failing = tap(names)
		.replace('ok 1 - case 1\n', 'not ok 1 - case 1\n')
		.replace('# 515 passed, 0 failed.', '# 514 passed, 1 failed.');
	const file = (kind) => path.join(directory, `r.${kind}.txt`);
	fs.writeFileSync(file('tap'), failing);
	fs.writeFileSync(file('stdout'), 'out');
	fs.mkdirSync(file('stderr'));
	const lines = await printed(() => reportFailure(directory, 'r'));
	const parsed = (line, prefix) => {
		assert.ok(line.startsWith(prefix), line.slice(0, 200));
		return JSON.parse(line.slice(prefix.length));
	};
	const manifest = parsed(lines[0], 'Native failure manifest: ');
	assert.deepEqual(
		[manifest.label, manifest.failed, manifest.passed, manifest.omitted_cases],
		['r', 1, 514, 3]
	);
	assert.equal(lines.filter((line) => line.startsWith('Native failure case: ')).length, 512);
	assert.equal(parsed(lines[1], 'Native failure case: ').name, 'case 1');
	assert.deepEqual(
		lines.slice(513, 515).map((line) => parsed(line, 'Native failure diagnostic: ').kind),
		['tap', 'stdout']
	);
	assert.equal(parsed(lines[515], 'Native diagnostic unavailable: ').kind, 'stderr');
	assert.equal(lines.length, 516);
	assert.deepEqual(await printed(() => reportFailure(directory, 'absent')), []);
}

/** A runtime that answers the plan of the tracked selection, one name per match. */
function plantedRuntime(directory, { fail = () => false, plan = (rows) => rows, answered } = {}) {
	const tracked = repoPaths.rel('github', 'ci/ahk-replay/windows-fixes.json');
	const selection = JSON.parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, tracked), 'utf8'));
	const names = selection.filters.flatMap(({ contains, expected_count }) =>
		Array.from({ length: expected_count }, (_, index) => `${contains} #${index}`)
	);
	const calls = [];
	const file = path.join(directory, 'ahk.exe');
	fs.writeFileSync(file, 'runtime');
	runtime = {
		path: file,
		answer(args, options) {
			calls.push({ args, options });
			const extra = args.slice(2);
			const results = options.env.ERGOPTI_AHK_RESULTS_FILE;
			if (extra[0] === '--dry-run') {
				const rows = names.map((name) => `core\ta.ahk\t${name}`);
				fs.writeFileSync(extra[1].slice('--dump-plan='.length), `${plan(rows).join('\n')}\n`);
				fs.writeFileSync(results, `1..${names.length}\n# dry-run - skipping execution.\n`);
			} else {
				const list = fs.readFileSync(extra[0].slice('--list='.length), 'utf8').trim().split('\n');
				if (extra[1] === '--reverse') list.reverse();
				fs.writeFileSync(results, `# OBSERVATION sample units=${list.length}\n${tap(list)}`);
			}
			answered?.(calls.length);
			return { status: fail(extra, calls.length) ? 1 : 0, signal: null, pid: 1 };
		}
	};
	return { file, names, calls, tracked, selection };
}

/** Runs the command; returns its printed lines, its summary and its failure. */
async function replayed(directory, ahk, more = []) {
	const output = fs.mkdtempSync(path.join(directory, 'out-')) + '-evidence';
	let error = null;
	const lines = await printed(async () => {
		try {
			await main(['--ahk', ahk, '--output', output, ...more]);
		} catch (caught) {
			error = caught;
		}
	});
	const file = path.join(output, 'summary.json');
	const summary = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
	return { lines, summary, error, output };
}

async function aWholeReplayIsReceived(directory) {
	const planted = plantedRuntime(directory);
	const count = planted.selection.expected_count;
	const done = await replayed(directory, planted.file);
	assert.equal(done.error, null, done.error?.stack);
	const sha = (file) => crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex');
	const { summary } = done;
	assert.equal(summary.status, 'passed');
	assert.equal(summary.selected_count, count);
	assert.equal(summary.selection_path, planted.tracked);
	assert.equal(summary.full_suite_qualified, false);
	assert.equal(summary.runtime_sha256, sha(planted.file));
	assert.equal(summary.selection_sha256, sha(path.join(repoPaths.REPO_ROOT, planted.tracked)));
	assert.equal(summary.tool_sha256, sha(require.resolve('../ci/windows-test-replay.cjs')));
	assert.deepEqual(summary.failures, []);
	assert.equal(summary.children.length, count + 2);
	assert.equal(summary.children.at(-1).label, 'reverse');
	assert.ok(summary.children.slice(1).every((child) => child.status === 'passed'));
	assert.equal(summary.children[1].manifest.passed, 1);
	assert.ok(Date.parse(summary.ended_at) >= Date.parse(summary.started_at));
	assert.ok(summary.duration_ms >= 0 && summary.duration_ms < 25 * 60 * 1000);
	assert.equal(done.lines[0], 'discovery: native exit 0, discovery received');
	assert.equal(
		done.lines[1],
		'Native observations: {"label":"case-1","records":["sample units=1"],"omitted":0}'
	);
	assert.equal(done.lines[2], 'case-1: native exit 0, 1 passed');
	assert.equal(done.lines.at(-1), `Replay evidence: ${done.output}`);
	const first = planted.calls[1].options;
	assert.deepEqual(
		[first.cwd, first.shell, first.windowsHide, first.killSignal, first.timeout, first.stdio[0]],
		[repoPaths.REPO_ROOT, false, true, 'SIGKILL', 120000, 'ignore']
	);
	assert.equal(planted.calls[1].args[0], '/ErrorStdOut');
	const written = JSON.parse(fs.readFileSync(path.join(done.output, 'selection.json'), 'utf8'));
	assert.deepEqual(written.selected, planted.names);
	assert.equal(written.discovery_sha256, sha(path.join(done.output, 'discovery.tsv')));
	const slower = await replayed(directory, planted.file, ['--timeout-ms', '300000']);
	assert.equal(slower.error, null);
	assert.equal(planted.calls.at(-1).options.timeout, 300000);
}

async function aBrokenReplayFailsWithItsEvidence(directory) {
	// One failing case does not stop the others nor the reversed run.
	const planted = plantedRuntime(directory, { fail: (extra, call) => call === 3 });
	const one = await replayed(directory, planted.file);
	assert.equal(one.error.message, 'case-2: native exit receipt failed');
	assert.equal(one.summary.status, 'failed');
	assert.equal(one.summary.error, one.error.message);
	assert.deepEqual(one.summary.failures, [one.error.message]);
	assert.equal(one.summary.children.length, planted.selection.expected_count + 2);
	assert.ok(
		one.lines.some((line) => line.startsWith('Native failure manifest: {"label":"case-2"'))
	);
	const reversed = plantedRuntime(directory, { fail: (extra) => extra[1] === '--reverse' });
	const last = await replayed(directory, reversed.file);
	assert.equal(last.error.message, 'reverse: native exit receipt failed');
	assert.ok(
		last.lines.some((line) => line.startsWith('Native failure manifest: {"label":"reverse"'))
	);
	const short = plantedRuntime(directory, { plan: (rows) => rows.slice(1) });
	const disagrees = await replayed(directory, short.file);
	assert.equal(disagrees.error.message, 'discovery TAP disagrees with native plan');
	assert.equal(short.calls.length, 1);
	const real = Date.now;
	let late = 0;
	Date.now = () => real() + late;
	try {
		const slow = plantedRuntime(directory, {
			answered: (call) => (late = call === 1 ? 25 * 60 * 1000 - 5000 : 25 * 60 * 1000 + 5000)
		});
		const expired = await replayed(directory, slow.file);
		assert.match(expired.error.message, /^case-2: total replay deadline exceeded$/m);
		// The last child had only what was left of the total.
		assert.ok(slow.calls[1].options.timeout <= 5000, String(slow.calls[1].options.timeout));
		assert.equal(slow.calls.length, 2);
	} finally {
		Date.now = real;
	}
}

/** The workflow's --self-test starts this file and fails when it does. */
async function theSelfTestOptionRunsThisFile() {
	const started = [];
	for (const status of [0, 3]) {
		runtime = {
			path: process.execPath,
			answer: (args) => (started.push(path.basename(args[0])), { status })
		};
		const running = main(['--self-test']);
		if (status === 0) await running;
		else await assert.rejects(running, /^Error: replay self-tests failed with status 3$/);
	}
	assert.deepEqual(started, Array(2).fill(path.basename(__filename)));
}

async function theCommandRefusesBeforeItRuns(directory) {
	const planted = plantedRuntime(directory);
	const refuses = async (more, message, ahk = planted.file) => {
		const done = await replayed(directory, ahk, more);
		assert.match(done.error?.message ?? '', message, more.join(' '));
		assert.equal(planted.calls.length, 0);
		return done;
	};
	for (const more of [['--other', 'x'], ['--ahk', planted.file], ['--selection']])
		await refuses(more, /^invalid option: --(other|ahk|selection)$/);
	for (const value of ['0', '1.5', '300001', 'x'])
		await refuses(['--timeout-ms', value], /^invalid child timeout$/);
	await refuses([], /^--ahk must name an existing runtime$/, directory);
	await assert.rejects(main([]), /^Error: --ahk must name an existing runtime$/);
	const outside = path.join(directory, 'outside.json');
	fs.writeFileSync(outside, '{}');
	for (const [selection, message] of [
		[outside, /^selection must be repository-relative$/],
		['C:\\plan.json', /^selection must be repository-relative$/],
		[path.relative(repoPaths.REPO_ROOT, outside), /^selection escapes repository$/],
		['AGENTS.md', /^selection must be JSON$/]
	])
		await refuses(['--selection', selection], message);
	await assert.rejects(main(['--ahk', planted.file, '--output', directory]), /EEXIST/);
	const sha = process.env.GITHUB_SHA;
	process.env.GITHUB_SHA = 'f'.repeat(40);
	try {
		const moved = await refuses([], /^checkout SHA differs from GITHUB_SHA$/);
		assert.equal(moved.summary.status, 'failed');
	} finally {
		if (sha === undefined) delete process.env.GITHUB_SHA;
		else process.env.GITHUB_SHA = sha;
	}
}

/** Without --output the evidence goes to a new temporary folder. */
async function theEvidenceHasAHome(directory) {
	const planted = plantedRuntime(directory);
	const temp = fs.mkdtempSync(path.join(directory, 'temp-'));
	const before = { TMPDIR: process.env.TMPDIR, TEMP: process.env.TEMP };
	Object.assign(process.env, { TMPDIR: temp, TEMP: temp });
	try {
		await printed(() => main(['--ahk', planted.file]));
	} finally {
		for (const [name, value] of Object.entries(before))
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
	}
	const [made] = fs.readdirSync(temp);
	assert.match(made, /^ahk-replay-/);
	assert.ok(fs.existsSync(path.join(temp, made, 'summary.json')));
}

async function run() {
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ahk-replay-selftest-'));
	try {
		aSelectionIsExact();
		anExecutionIsItsPlanInOrder();
		onlyNumericObservationsAreRead();
		aFailureIsDiagnosedInBounds(directory);
		await anInvocationNeedsItsOwnReceipt(directory);
		await aFailureReportIsBounded(directory);
		const sha = process.env.GITHUB_SHA;
		delete process.env.GITHUB_SHA;
		try {
			await aWholeReplayIsReceived(directory);
			await aBrokenReplayFailsWithItsEvidence(directory);
			await theCommandRefusesBeforeItRuns(directory);
			await theEvidenceHasAHome(directory);
			await theSelfTestOptionRunsThisFile();
		} finally {
			runtime = null;
			if (sha !== undefined) process.env.GITHUB_SHA = sha;
		}
		console.log(
			'Replay self-tests passed: selection, receipts, ordering, freshness and child exit.'
		);
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

process.exitCode = 1;
run().then(
	() => (process.exitCode = 0),
	(error) => console.error(error)
);
