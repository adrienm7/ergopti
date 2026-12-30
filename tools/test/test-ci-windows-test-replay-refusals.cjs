// tools/test/test-ci-windows-test-replay-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Windows Test Replay Refusal Tests
 * DESCRIPTION:
 * Reads what the replay says for each selection, plan, receipt and report it
 * refuses, and what it writes beside an invocation.
 *
 * ROOT CAUSE ENCODED:
 * Refusals were checked only for throwing, so one refusal could stand in for
 * another and a maintainer could be told the wrong thing.
 * ==============================================================================
 */

'use strict';

const {
	plantedRuntime,
	printed,
	replayed,
	setRuntime,
	tap
} = require('./fixtures/windows-replay-runtime.cjs');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const {
	failureManifest,
	invocation,
	nativeChild,
	numericObservations,
	parsePlan,
	reportFailure,
	selectTests,
	validateExecution
} = require('../ci/windows/windows-test-replay.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/windows/windows-test-replay.cjs');
const says = (message) => (error) => {
	assert.equal(error.message, message);
	return true;
};

function aPlanIsReadOrRefused() {
	const row = { group: 'core', file: 'a.ahk', name: 'A' };
	assert.deepEqual(parsePlan('\uFEFFcore\ta.ahk\tA\r\ncore\ta.ahk\tA\n'), [row, row]);
	for (const empty of ['', '\n', '\uFEFF'])
		assert.throws(() => parsePlan(empty), says('native discovery plan is empty'));
	for (const bad of ['core\ta.ahk', 'core\ta.ahk\t', 'a\tb\tc\td'])
		assert.throws(() => parsePlan(`x\ty\tz\n${bad}`), says('malformed native discovery row'), bad);
}

function aSelectionSaysWhatItRefuses() {
	const plan = parsePlan('g\tf\tAlpha\ng\tf\tBeta\n');
	const entry = { contains: 'alpha', expected_count: 1 };
	const good = { expected_count: 1, filters: [entry] };
	assert.deepEqual(selectTests(plan, good), ['Alpha']);
	const refuses = (change, message) =>
		assert.throws(() => selectTests(plan, { ...good, ...change }), says(message), message);
	for (const [field, label] of [
		['native_proxy_relay_owner_e2e', 'native proxy relay owner E2E'],
		['native_http_client_e2e', 'native HTTP E2E'],
		['native_hotstring_e2e', 'native hotstring E2E']
	])
		refuses({ [field]: 'true' }, `${label} selection must be Boolean`);
	for (const expected_count of [0, -1, 1.5, '1'])
		refuses({ expected_count }, 'invalid total expected_count');
	for (const filters of [[], 'alpha', undefined])
		refuses({ filters }, 'selection filters are required');
	for (const contains of ['', '  ', 5])
		refuses({ filters: [{ ...entry, contains }] }, 'invalid filter');
	for (const expected_count of [0, 1.5, undefined])
		refuses({ filters: [{ ...entry, expected_count }] }, 'invalid filter expected_count');
	refuses({ filters: [entry, { ...entry, contains: 'ALPHA' }] }, 'duplicate filter: alpha');
	refuses({ filters: [{ ...entry, expected_count: 2 }] }, 'filter alpha: expected 2, found 1');
	refuses(
		{ filters: [entry, { contains: 'lph', expected_count: 1 }] },
		'duplicate or overlapping selection: Alpha'
	);
	refuses({ expected_count: 2 }, 'selected total disagrees with expected_count');
}

function anExecutionSaysWhatItRefuses() {
	const names = ['A', 'B'];
	const good = tap(names);
	assert.equal(validateExecution(good, names).passed, 2);
	const untimed = good.replace(/^# duration_ms.*\n/gm, '');
	for (const text of [untimed, `# dry-run - skipping execution.\n${good}`])
		assert.throws(
			() => validateExecution(text, names),
			says('execution receipt is dry-run or lacks timings')
		);
	const broken = good.replace('1..2', '1..3');
	assert.throws(() => validateExecution(broken, names), /^Error: incomplete native manifest: \S/);
	// Every reason of the validator is told, one after the other.
	assert.throws(() => validateExecution(broken, names), /incomplete native manifest: [^;]+; \S/);
	const failed = good
		.replace('ok 1', 'not ok 1')
		.replace('# 2 passed, 0 failed.', '# 1 passed, 1 failed.');
	assert.throws(
		() => validateExecution(failed, names),
		says('native test failures or wrong count')
	);
}

function aLongObservationIsDropped() {
	const field = (length) => ` k${'x'.repeat(length - 1)}=${'1'.repeat(20)}`;
	const record = (size) => {
		const fields = field(64).repeat(11);
		const rest = size - 'sample'.length - fields.length;
		return `sample${fields}${field(rest - ' ='.length - 20)}`;
	};
	const kept = record(1024);
	assert.equal(kept.length, 1024);
	const read = numericObservations(`# OBSERVATION ${kept}\n# OBSERVATION ${record(1025)}\n`);
	assert.deepEqual(read, { records: [kept], omitted: 0 });
}

/** The exact budget is still parsed, and the report keeps every count and bound. */
async function aManifestReportKeepsItsBounds(directory) {
	const file = path.join(directory, 'm.tap.txt');
	fs.writeFileSync(file, '');
	fs.truncateSync(file, 16 * 1024 * 1024);
	assert.equal(failureManifest(file).skipped, undefined);
	fs.truncateSync(file, 16 * 1024 * 1024 + 1);
	const big = await printed(() => reportFailure(directory, 'm'));
	assert.equal(
		big[0],
		`Native failure manifest: ${JSON.stringify({ label: 'm', skipped: 'TAP exceeds diagnostic parse budget', bytes: 16 * 1024 * 1024 + 1, errors: [], omitted_cases: 0 })}`
	);
	const long = 'n'.repeat(3000);
	fs.writeFileSync(file, tap([long]));
	const named = await printed(() => reportFailure(directory, 'm'));
	const json = (line) => JSON.parse(line.slice(line.indexOf('{')));
	assert.equal(json(named[1]).name, long.slice(0, 2048));
	const manifest = json(named[0]);
	for (const key of ['complete', 'planned', 'executed_count', 'timed_count', 'passed', 'failed'])
		assert.ok(Object.hasOwn(manifest, key), key);
	const own = failureManifest(file);
	for (const key of ['not_executed', 'skipped'])
		assert.equal(Object.hasOwn(manifest, key), Object.hasOwn(own, key), key);
	const stray = Array.from({ length: 30 }, (_, at) => `ok ${at + 5} - ${long}`).join('\n');
	fs.writeFileSync(file, `1..1\n# duration_ms ${long}\n${stray}\n`);
	const errors = failureManifest(file).errors;
	assert.ok(
		errors.length > 20 && errors.some((error) => error.length > 2048),
		String(errors.length)
	);
	const reported = json((await printed(() => reportFailure(directory, 'm')))[0]).errors;
	assert.deepEqual(
		reported,
		errors.slice(0, 20).map((error) => error.slice(0, 2048))
	);
}

/** An invocation whose runtime writes its receipt as `write` decides. */
function invoke(directory, label, write, children = []) {
	const execute = async (_, args, context) => {
		write(context, children);
		return { native_exit_code: 0, timeout: false, signal: null };
	};
	return invocation(directory, label, 'fake-ahk', ['--x'], 1000, children, execute);
}
const receiptOf = (directory, label) =>
	JSON.parse(fs.readFileSync(path.join(directory, `${label}.receipt.json`), 'utf8'));
const writes = (offset) => (context, children) => {
	fs.writeFileSync(context.tap, 'T');
	fs.writeFileSync(context.stdout, 'out');
	if (offset === undefined) return;
	const at = (children.at(-1).started_ms + offset) / 1000;
	fs.utimesSync(context.tap, at, at);
};

async function anInvocationRecordsWhatItSaw(directory) {
	const children = [];
	// The clock is driven: the runtime takes exactly forty milliseconds.
	const real = process.hrtime.bigint;
	let now = 1000000000n;
	process.hrtime.bigint = () => now;
	const slow = async (_, args, context) => {
		now += 40000000n;
		writes()(context);
		return { native_exit_code: 0, timeout: false, signal: null };
	};
	let done;
	try {
		done = await invocation(directory, 'kept', 'fake-ahk', ['--x'], 1000, children, slow);
	} finally {
		process.hrtime.bigint = real;
	}
	assert.equal(done.tap, 'T');
	const written = receiptOf(directory, 'kept');
	assert.equal(
		fs.readFileSync(path.join(directory, 'kept.receipt.json'), 'utf8'),
		`${JSON.stringify(written, null, 2)}\n`
	);
	assert.deepEqual(written.command.slice(0, 2), ['fake-ahk', '/ErrorStdOut']);
	assert.equal(written.status, 'received');
	assert.equal(written.duration_ms, 40);
	assert.deepEqual(Object.keys(written.artifacts), ['tap', 'stdout']);
	assert.deepEqual(written.artifacts.stdout, {
		path: path.join(directory, 'kept.stdout.txt'),
		bytes: 3,
		sha256: crypto.createHash('sha256').update('out').digest('hex')
	});
	await invoke(directory, 'edge', writes(-999));
	await assert.rejects(invoke(directory, 'old', writes(-1000.5)), says('stale native TAP receipt'));
	assert.equal(receiptOf(directory, 'old').status, 'failed');
	assert.equal(receiptOf(directory, 'old').error, 'stale native TAP receipt');
	await assert.rejects(
		invoke(directory, 'none', () => {}),
		says('native TAP receipt missing')
	);
	await assert.rejects(invoke(directory, 'kept', writes()), says('stale invocation receipt'));
	const left = path.join(directory, 'left.stderr.txt');
	fs.writeFileSync(left, '');
	await assert.rejects(
		invoke(directory, 'left', () => assert.fail('nothing may run')),
		says(`stale invocation artifact: ${left}`)
	);
}

async function aChildSaysHowItEnded(directory) {
	const context = (label, timeout_ms) => ({
		stdout: path.join(directory, `${label}.out`),
		stderr: path.join(directory, `${label}.err`),
		tap: path.join(directory, `${label}.tap`),
		timeout_ms
	});
	const slept = await nativeChild(
		process.execPath,
		['-e', 'setTimeout(() => {}, 20000)'],
		context('slept', 200)
	);
	assert.deepEqual([slept.timeout, slept.signal, slept.native_exit_code], [true, 'SIGKILL', null]);
	const none = await nativeChild(path.join(directory, 'no-ahk'), [], context('none', 5000));
	assert.equal(none.timeout, false);
	assert.match(none.process_error, /ENOENT/);
	const told = await nativeChild(
		process.execPath,
		['-e', 'process.stdout.write(process.env.ERGOPTI_AHK_RESULTS_FILE)'],
		context('told', 5000)
	);
	assert.equal(told.process_error, null);
	assert.equal(fs.readFileSync(path.join(directory, 'told.out'), 'utf8'), context('told').tap);
}

async function aReplayRefusesWrongReceipts(directory) {
	const renamed = plantedRuntime(directory, {
		receipt: (text, list) => (list.length === 1 ? tap(['another']) : text)
	});
	const wrong = await replayed(directory, renamed.file);
	assert.match(wrong.error.message, /^case-1: native manifest names\/order differ/);
	const first = receiptOf(wrong.output, 'case-1');
	assert.deepEqual([first.status, first.manifest.passed], ['failed', 1]);
	assert.match(first.error, /names\/order differ/);
	const quiet = plantedRuntime(directory, { receipt: (text, list) => tap(list) });
	const silent = await replayed(directory, quiet.file);
	assert.equal(silent.error, null);
	assert.ok(!silent.lines.some((line) => line.startsWith('Native observations')));
	const labels = silent.summary.children.map((child) => child.label);
	assert.deepEqual(labels.slice(0, 3), ['discovery', 'case-1', 'case-2']);
	const listed = (name) => fs.readFileSync(path.join(silent.output, name), 'utf8');
	assert.equal(listed('case-1.list.txt'), `${quiet.names[0]}\n`);
	assert.equal(listed('case-2.list.txt'), `${quiet.names[1]}\n`);
	const shortest = plantedRuntime(directory);
	const brief = await replayed(directory, shortest.file, ['--timeout-ms', '1']);
	assert.equal(brief.error, null);
	assert.equal(shortest.calls[0].options.timeout, 1);
	for (const discovery of [
		(text) => text.replace('# dry-run - skipping execution.\n', ''),
		(text) => `${text}RUNNING 1/1 - x\n`,
		(text) => `${text}not ok 1 - x\n`,
		(text) => `${text}${text.split('\n')[0]}\n`
	]) {
		const refused = await replayed(directory, plantedRuntime(directory, { discovery }).file);
		assert.equal(refused.error.message, 'discovery TAP disagrees with native plan');
	}
	const ids = { GITHUB_RUN_ID: '7', GITHUB_RUN_ATTEMPT: '2' };
	const before = Object.fromEntries(Object.keys(ids).map((name) => [name, process.env[name]]));
	try {
		for (const values of [ids, {}]) {
			for (const name of Object.keys(ids))
				if (values[name]) process.env[name] = values[name];
				else delete process.env[name];
			const run = await replayed(directory, plantedRuntime(directory).file);
			assert.deepEqual(
				[run.summary.github_run_id, run.summary.github_run_attempt],
				[values.GITHUB_RUN_ID ?? null, values.GITHUB_RUN_ATTEMPT ?? null]
			);
		}
	} finally {
		for (const [name, value] of Object.entries(before))
			if (value === undefined) delete process.env[name];
			else process.env[name] = value;
	}
}

const ORDER = repoPaths.rel('github', 'ci/ahk-replay/windows-gesture-watcher-order.json');
const ORDER_FILE = path.join(repoPaths.REPO_ROOT, ORDER);

/** A runtime where the tests of `before` run first in the module of the red one. */
function redAfter(directory, guilty, before, answered) {
	const { order_culprit_module: module } = JSON.parse(fs.readFileSync(ORDER_FILE, 'utf8'));
	return plantedRuntime(directory, {
		answered,
		tracked: ORDER,
		plan: (rows) => [
			...before.map((name) => `${module}\ta.ahk\t${name}`),
			...rows.map((row) => row.replace(/^core/, module))
		],
		discovery: (listed) => listed.replace(/^1\.\.(\d+)$/m, (_, n) => `1..${+n + before.length}`),
		receipt: (text, list) =>
			list.includes(guilty)
				? text.replace(`\nok ${list.length} - `, `\nnot ok ${list.length} - `)
				: text
	});
}

/** The search says each set it ran, in the order of the plan, and the ones still red. */
async function theSearchOfACulpritIsFollowed(directory) {
	const planted = redAfter(directory, 'one', ['one', 'two', 'three', 'four']);
	const done = await replayed(directory, planted.file, ['--selection', ORDER]);
	assert.equal(done.error, null, done.error?.stack);
	assert.deepEqual(done.summary.order_culprit, ['one'], 'the first test of the module too');
	assert.deepEqual(
		done.lines.filter((line) => /^(?:order-\d|still red)/.test(line) && !/native/.test(line)),
		[
			'order-1: red after 4 test(s)',
			'order-2: red after 2 test(s)',
			'still red after 2 of the 4 tests before it',
			'order-3: red after 1 test(s)',
			'still red after 1 of the 4 tests before it'
		]
	);
	const searches = planted.calls.map(({ args }) => args.slice(2)).slice(3);
	assert.deepEqual(
		searches.map(([list, ...more]) => [path.basename(list), ...more]),
		[1, 2, 3].map((n) => [`order-${n}.list.txt`, '--list-order'])
	);
	const listed = fs.readFileSync(path.join(done.output, 'order-3.list.txt'), 'utf8');
	assert.equal(listed, `one\n${planted.names[0]}\n`);
	const green = redAfter(directory, 'nobody', ['one']);
	const quiet = await replayed(directory, green.file, ['--selection', ORDER]);
	assert.deepEqual(quiet.summary.order_culprit, []);
	assert.ok(quiet.lines.includes('order-1: green after 1 test(s)'));
}

/** A list a test left under a name the replay is about to write is evidence: it stays. */
async function aPlantedListIsNeverOverwritten(directory) {
	const before = ['one', 'two'];
	for (const [name, call, after] of [
		['case-1.list.txt', 1, 1],
		['reverse.list.txt', 2, 2],
		['order-1.list.txt', 3, 3]
	]) {
		const planted = redAfter(directory, 'one', before, (count) => {
			if (count !== call) return;
			const [folder] = fs.readdirSync(directory).filter((one) => one.endsWith('-evidence'));
			fs.writeFileSync(path.join(directory, folder, name), 'theirs');
		});
		const done = await replayed(directory, planted.file, ['--selection', ORDER]);
		assert.match(done.error?.message ?? '', new RegExp(`EEXIST.*${name}`), name);
		assert.equal(fs.readFileSync(path.join(done.output, name), 'utf8'), 'theirs');
		assert.equal(planted.calls.length, after);
		assert.equal(done.summary.status, 'failed');
		fs.rmSync(done.output, { recursive: true });
	}
}

/** A culprit is looked for one red test at a time. */
async function twoRedTestsAreNotSearchedTogether(directory) {
	const real = fs.readFileSync;
	const two = JSON.parse(real(ORDER_FILE, 'utf8'));
	two.expected_count = two.filters[0].expected_count = 2;
	fs.readFileSync = (file, ...more) =>
		String(file) === ORDER_FILE ? JSON.stringify(two) : real(file, ...more);
	try {
		const planted = redAfter(directory, 'one', ['one']);
		const done = await replayed(directory, planted.file, ['--selection', ORDER]);
		assert.equal(done.error?.message, 'an order culprit is looked for one test at a time');
	} finally {
		fs.readFileSync = real;
	}
}

function theCommandLineSaysWhatItRefuses() {
	const run = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { encoding: 'utf8' });
	for (const args of [['--nothing'], ['--self-test', 'x']]) {
		const refused = run(...args);
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, new RegExp(`^Error: invalid option: ${args[0]}\\n\\s+at `));
		assert.equal(refused.stdout, '');
	}
	assertSilentImport(SCRIPT);
}

process.exitCode = 1;
(async () => {
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ahk-replay-refusals-'));
	const sha = process.env.GITHUB_SHA;
	delete process.env.GITHUB_SHA;
	try {
		aPlanIsReadOrRefused();
		aSelectionSaysWhatItRefuses();
		anExecutionSaysWhatItRefuses();
		aLongObservationIsDropped();
		theCommandLineSaysWhatItRefuses();
		await aManifestReportKeepsItsBounds(directory);
		await anInvocationRecordsWhatItSaw(directory);
		await aChildSaysHowItEnded(directory);
		await aReplayRefusesWrongReceipts(directory);
		await theSearchOfACulpritIsFollowed(directory);
		await twoRedTestsAreNotSearchedTogether(directory);
		await aPlantedListIsNeverOverwritten(fs.mkdtempSync(path.join(directory, 'planted-')));
		console.log('PASS Windows test replay refusals: what each one says and writes');
		process.exitCode = 0;
	} finally {
		setRuntime(null);
		if (sha !== undefined) process.env.GITHUB_SHA = sha;
		fs.rmSync(directory, { recursive: true, force: true });
	}
})().catch((error) => console.error(error));
