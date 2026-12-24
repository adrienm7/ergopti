// tools/test/mutation/tools/diagnostics/lease-silence.test.js

/**
 * ==============================================================================
 * MODULE: Lease Silence Evidence Tests
 * DESCRIPTION: The one-case transcript judge, child status, epoch, compiler input
 * binding and command line of lease_silence_xctest_evidence.cjs, with a fake git.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const r = require('./lib/repo.cjs');
const lease = h.fresh('lease_silence_xctest_evidence.cjs');

const SUITE = 'KarabinerLeaseWorkerTests';
const METHOD = 'testRealInnerSilenceExitZeroBecomesOuterFailureAfterReady';
const NAME = `-[ErgoptiPlusTests.${SUITE} ${METHOD}]`;
const ROOT = 'Selected tests';
const BUNDLE = 'ErgoptiPlusPackageTests.xctest';
const count = (seconds = '17.752 (17.752)') =>
	`\t Executed 1 test, with 0 failures (0 unexpected) in ${seconds} seconds`;
const PASSING = (duration = '17.752') => [
	h.SUITE_LINE(ROOT, 'started'),
	h.SUITE_LINE(BUNDLE, 'started'),
	h.SUITE_LINE(SUITE, 'started'),
	`Test Case '${NAME}' started.`,
	`Test Case '${NAME}' passed (${duration} seconds).`,
	h.SUITE_LINE(SUITE, 'passed'),
	count(),
	h.SUITE_LINE(BUNDLE, 'passed'),
	count(),
	h.SUITE_LINE(ROOT, 'passed'),
	count()
];
const judge = (lines) => lease.evaluate(h.text(lines), 0, 0);
const errors = (lines) => judge(lines).errors;
const replaced = (at, line) => {
	const lines = PASSING();
	lines.splice(at, 1, line);
	return lines;
};

test('the frozen identities are exact', () => {
	assert.equal(lease.SUITE, SUITE);
	assert.equal(lease.METHOD, METHOD);
	assert.equal(lease.NAME, NAME);
	assert.equal(lease.FILTER, `(^|[.])${SUITE}[/.]${METHOD}$`);
});

test('one complete serial case yields the exact verdict', () => {
	const lines = PASSING();
	lines.splice(4, 0, '', '  ', 'narrative: error without colon', 'xerror: no', 'tests skippedx');
	assert.deepEqual(judge(lines), {
		schema: 1,
		scope: 'native-paired-lease-silence-only',
		complete: true,
		method: METHOD,
		observed: 1,
		case_duration_seconds: 17.752,
		script_status: 0,
		capture_status: 0,
		errors: [],
		native_karabiner_qualified: false,
		hammerspoon_scheduling_qualified: false,
		user_exit73_resolved: false,
		full_suite_qualified: false
	});
});

test('the native duration lies between the silence budget and one minute', () => {
	for (const good of ['17.5', '18', '60', '59.9999']) {
		assert.deepEqual(errors(PASSING(good)), [], good);
		assert.equal(judge(PASSING(good)).case_duration_seconds, Number(good));
	}
	for (const [bad, kept] of [
		['17.4999', 17.4999],
		['60.0001', null],
		['0', 0],
		['.5', null],
		['1e2', null]
	]) {
		const result = judge(PASSING(bad));
		assert(result.errors.includes('native-duration'), bad);
		assert.equal(result.case_duration_seconds, kept, bad);
	}
	const singular = replaced(4, `Test Case '${NAME}' passed (18 second).`);
	assert.deepEqual(errors(singular), []);
	for (const line of [
		`Test Case '${NAME}' passed (18 seconds). x`,
		`Test Case '${NAME}' passed (18 seconds)`,
		`Test Case '${NAME}' passed (18x seconds).`
	]) {
		const result = judge(replaced(4, line));
		assert.deepEqual(result.errors, ['native-duration', 'incomplete'], line);
		assert.equal(result.observed, 0);
		assert.equal(result.case_duration_seconds, null);
	}
});

test('each frame must be the expected one', () => {
	assert.deepEqual(errors(replaced(3, `Test Case '${NAME}' started. x`)), ['start']);
	assert.deepEqual(errors(replaced(0, h.SUITE_LINE('All tests', 'started'))), ['test-frame']);
	assert.deepEqual(errors(replaced(5, h.SUITE_LINE(SUITE, 'failed'))), ['test-frame']);
	assert.deepEqual(errors([...PASSING(), h.SUITE_LINE(ROOT, 'started')]), [
		'test-frame',
		'incomplete'
	]);
	const otherCase = replaced(4, "Test Case 'o' passed (18 seconds).");
	assert.deepEqual(errors(otherCase), ['test-frame', 'incomplete']);
	assert.equal(judge(otherCase).observed, 0);
	assert.deepEqual(errors(PASSING().slice(0, -1)), ['incomplete']);
	assert.deepEqual(errors([]), ['incomplete']);
	assert.equal(judge([]).observed, 0);
	for (const [label, lines] of h.corruptions(PASSING()))
		if (!/^swap [0-9]+ \t Executed/.test(label)) assert.notDeepEqual(errors(lines), [], label);
});

test('a summary is anchored and exact', () => {
	for (const good of ['17', '17.5', '17 (18)', '17.1 (18.25)'])
		assert.deepEqual(errors(replaced(6, count(good))), [], good);
	assert.deepEqual(errors(replaced(6, count().replace('1 test,', '1 tests,'))), []);
	for (const bad of [
		count() + ' x',
		' Executed 2 tests, with 0 failures (0 unexpected) in 1 seconds',
		count().replace('0 failures', '1 failures'),
		count().replace('0 unexpected', '1 unexpected'),
		count('x'),
		count('1 (x)')
	])
		assert.deepEqual(errors(replaced(6, bad)), ['summary'], bad);
	const lines = PASSING();
	lines.splice(5, 0, 'x ' + count().trim(), 'x Test Suite nonsense');
	assert.deepEqual(errors(lines), []);
});

test('native diagnostics and skips are refused', () => {
	for (const line of [
		'error: x',
		'fatal error: x',
		'/a.swift:1: error: x',
		'a: fatal error: x',
		'With 1 test skipped',
		'2 tests skipped'
	]) {
		const lines = PASSING();
		lines.splice(4, 0, line);
		assert.deepEqual(errors(lines), ['native-diagnostic'], line);
	}
});

test('pipeline statuses must be canonical and zero', () => {
	for (const [swift, capture] of [
		[1, 0],
		[0, 1],
		['255', 0]
	]) {
		const result = lease.evaluate(h.text(PASSING()), swift, capture);
		assert.deepEqual(result.errors, ['pipeline']);
		assert.equal(result.complete, false);
		assert.equal(result.script_status, Number(swift));
		assert.equal(result.capture_status, Number(capture));
	}
	for (const bad of [256, '01', -1, '', 'x1', '1x', '1000'])
		assert.throws(() => lease.evaluate('', bad, 0), {
			message: 'Lease silence pipeline status refused.'
		});
});

test('the direct Swift status is required besides the wrappers', () => {
	const good = h.text(PASSING());
	const direct = lease.evaluateDirect(good, 0, 0, 0);
	assert.equal(direct.complete, true);
	assert.equal(direct.swift_status, 0);
	assert.deepEqual(direct.errors, []);
	const failed = lease.evaluateDirect(good, 3, 0, 0);
	assert.equal(failed.complete, false);
	assert.equal(failed.swift_status, 3);
	assert.deepEqual(failed.errors, ['pipeline']);
	assert.deepEqual(lease.evaluateDirect(good, 3, 1, 0).errors, ['pipeline']);
	assert.deepEqual(lease.evaluateDirect(good, 0, 1, 0).errors, ['pipeline']);
});

test('the child status is one canonical line', () => {
	for (const [text, value] of [
		['0\n', 0],
		['1\n', 1],
		['10\n', 10],
		['255\n', 255]
	])
		assert.equal(lease.parseChildStatus(text), value);
	for (const bad of ['0', '01\n', ' 1\n', '1 \n', '1\n\n', 'x\n1\n', '1000\n', '-1\n', 1, null])
		assert.throws(() => lease.parseChildStatus(bad), {
			message: 'Lease silence direct child status refused.'
		});
	assert.throws(() => lease.parseChildStatus('256\n'), /pipeline status refused/);
	// An object that would stringify to a status is not text.
	assert.throws(() => lease.parseChildStatus({ toString: () => '1\n' }), /direct child status/);
});

test('the epoch is closed', () => {
	const good = [r.CANDIDATE, '1' + '0'.repeat(19), '999999', 'amd64'];
	assert.deepEqual(lease.context(...good), {
		candidate: good[0],
		run_id: good[1],
		run_attempt: good[2],
		architecture: 'amd64'
	});
	assert.equal(lease.context(r.CANDIDATE, '5', '1', 'arm64').architecture, 'arm64');
	const bad = [
		['c'.repeat(39), '1', '1', 'arm64'],
		['x' + r.CANDIDATE, '1', '1', 'arm64'],
		[r.CANDIDATE + 'x', '1', '1', 'arm64'],
		[r.CANDIDATE, '0', '1', 'arm64'],
		[r.CANDIDATE, 'x1', '1', 'arm64'],
		[r.CANDIDATE, '1x', '1', 'arm64'],
		[r.CANDIDATE, '1' + '0'.repeat(20), '1', 'arm64'],
		[r.CANDIDATE, '1', '0', 'arm64'],
		[r.CANDIDATE, '1', 'x1', 'arm64'],
		[r.CANDIDATE, '1', '1x', 'arm64'],
		[r.CANDIDATE, '1', '1000000', 'arm64'],
		[r.CANDIDATE, '1', '1', 'x64']
	];
	for (const args of bad)
		assert.throws(() => lease.context(...args), {
			message: 'Lease silence source epoch refused.'
		});
});

const LAUNCHER = r.LAUNCHER;
const REPO = path.resolve(h.TOOLS, '..');
const TEST_FILE = `${r.TESTS}/RemapLeaseWorkerTests.swift`;
const WORKER_FILE = `${LAUNCHER}/Sources/ErgoptiPlus/RemapLeaseWorker.swift`;
const SOURCE = fs.readFileSync(path.join(REPO, TEST_FILE), 'utf8');
const WORKER = fs.readFileSync(path.join(REPO, WORKER_FILE), 'utf8');

test('the frozen native method and test role are admitted, any change is not', () => {
	assert.doesNotThrow(() => lease.validateNativeSources(SOURCE, WORKER));
	const refused = (source, worker, message) =>
		assert.throws(() => lease.validateNativeSources(source, worker), { message });
	const declaration = `\tfunc ${METHOD}(`;
	const marker = '\tcase "lease-inner-silence":';
	const unavailable = 'Lease silence method unavailable.';
	refused(SOURCE.replace(declaration, '\tfunc other('), WORKER, unavailable);
	refused(SOURCE + declaration, WORKER, unavailable);
	const start = SOURCE.indexOf(declaration);
	const end = SOURCE.indexOf('\n\t#endif', start);
	const changed = 'Lease silence method changed.';
	refused(
		SOURCE.slice(0, start + declaration.length + 9) +
			' ' +
			SOURCE.slice(start + declaration.length + 9),
		WORKER,
		changed
	);
	refused(SOURCE.slice(0, end), WORKER, changed);
	// Text outside the frozen body is free.
	lease.validateNativeSources(`\t#endif\n${SOURCE}// trailing\n`, WORKER);
	const absent = 'Lease silence test-only role unavailable.';
	refused(SOURCE, WORKER.replace(marker, '\tcase "other":'), absent);
	refused(SOURCE, WORKER + marker, absent);
	const role = WORKER.indexOf(marker);
	const roleEnd = WORKER.indexOf('\n\tcase ', role + 1);
	const roleChanged = 'Lease silence test-only role changed.';
	refused(SOURCE, WORKER.slice(0, roleEnd - 2) + WORKER.slice(roleEnd - 1), roleChanged);
	refused(SOURCE, WORKER.slice(0, roleEnd), roleChanged);
	lease.validateNativeSources(SOURCE, `// lead\n\tcase x\n${WORKER}`);
});

const EXTRA = [
	'.github/workflows/ci-macos.yml',
	'tools/diagnostics/lease_silence_xctest_evidence.cjs',
	'tools/diagnostics/run_lease_silence_native.sh',
	'tools/diagnostics/lease_silence_swift_child.sh',
	'tools/test/test-lease-silence-xctest-evidence.cjs',
	'tools/diagnostics/swift_xctest_evidence.cjs',
	'tools/diagnostics/native_pac_source_evidence.cjs',
	'tools/ci/dev-release-qualification.cjs'
];
const EPOCH = { candidate: r.CANDIDATE, run_id: '7', run_attempt: '2', architecture: 'arm64' };

/** A clean checkout holding the launcher and every extra input. */
function checkout(t, architecture = 'arm64') {
	const files = { [TEST_FILE]: SOURCE, [WORKER_FILE]: WORKER, 'outside.txt': 'no\n' };
	for (const extra of EXTRA) files[extra] = extra + '\n';
	const repository = r.repository(t, files);
	h.patch(t, process, { platform: 'darwin', arch: architecture === 'arm64' ? 'arm64' : 'x64' });
	h.patch(t, process.env, {
		RUNNER_ARCH: architecture === 'arm64' ? 'ARM64' : 'X64',
		GITHUB_ACTIONS: 'true',
		GITHUB_EVENT_NAME: 'workflow_dispatch',
		ERGOPTI_DEV_RELEASE_RELEASE: 'false',
		GITHUB_SHA: r.CANDIDATE,
		GITHUB_RUN_ID: '7',
		GITHUB_RUN_ATTEMPT: '2'
	});
	return repository;
}

test('the source receipt binds the launcher and runner inputs', (t) => {
	const { root, calls } = checkout(t);
	const receipt = lease.sourceReceipt(root, { ...EPOCH });
	const files = [TEST_FILE, WORKER_FILE, ...EXTRA];
	assert.deepEqual(receipt, {
		schema: 1,
		scope: 'native-paired-lease-silence-only',
		...EPOCH,
		sources: r.hashes(root, files)
	});
	assert.deepEqual(Object.keys(receipt.sources), [...files].sort());
	assert.deepEqual(
		calls.map((call) => call.args),
		[
			['rev-parse', 'HEAD'],
			['diff', '--exit-code', 'HEAD', '--'],
			['ls-files', '--others', '-z', '--', `${LAUNCHER}/Sources`, `${LAUNCHER}/Tests`],
			['ls-files', '--others', '-z', '--', LAUNCHER],
			...EXTRA.map((file) => ['ls-files', '--error-unmatch', '--', file]),
			['ls-files', '-z', '--', LAUNCHER, ...EXTRA]
		]
	);
	for (const call of calls)
		assert.deepEqual(call.options, { cwd: root, encoding: 'utf8', stdio: 'pipe' });
});

test('an amd64 host binds the x64 runner names', (t) => {
	const { root } = checkout(t, 'amd64');
	const epoch = { ...EPOCH, architecture: 'amd64' };
	assert.equal(lease.sourceReceipt(root, epoch).architecture, 'amd64');
	assert.throws(() => lease.sourceReceipt(root, EPOCH), /native host epoch refused/);
});

test('the receipt refuses any other host or workflow', (t) => {
	const { root } = checkout(t);
	const refusal = { message: 'Lease silence native host epoch refused.' };
	const probe = (object, key, value) => {
		const old = object[key];
		h.patch(t, object, { [key]: value });
		assert.throws(() => lease.sourceReceipt(root, EPOCH), refusal, key);
		if (object === process.env) process.env[key] = old;
		else Object.defineProperty(object, key, { value: old, configurable: true });
	};
	probe(process, 'platform', 'linux');
	probe(process, 'arch', 'x64');
	probe(process.env, 'RUNNER_ARCH', 'X64');
	probe(process.env, 'GITHUB_ACTIONS', 'false');
	probe(process.env, 'GITHUB_EVENT_NAME', 'push');
	probe(process.env, 'ERGOPTI_DEV_RELEASE_RELEASE', 'true');
	probe(process.env, 'GITHUB_SHA', 'd'.repeat(40));
	probe(process.env, 'GITHUB_RUN_ID', '8');
	probe(process.env, 'GITHUB_RUN_ATTEMPT', '3');
	assert.equal(lease.sourceReceipt(root, EPOCH).schema, 1);
	assert.throws(() => lease.sourceReceipt(root, { ...EPOCH, run_id: '0' }), /source epoch refused/);
});

test('the receipt refuses a changed, unbound or incomplete checkout', (t) => {
	const { root, state } = checkout(t);
	const refused = (message) => assert.throws(() => lease.sourceReceipt(root, EPOCH), { message });
	state.head = 'd'.repeat(40);
	refused('Lease silence HEAD changed.');
	state.head = r.CANDIDATE;
	state.refuse = (args) => args[0] === 'diff';
	refused('git refused');
	state.refuse = null;
	for (const other of [
		`${LAUNCHER}/Sources/x`,
		`${LAUNCHER}/Tests/x`,
		`${LAUNCHER}/Package.swift`,
		`${LAUNCHER}/Package@swift-6.0.swift`
	]) {
		state.others = [other];
		refused('Lease silence unbound compiler input.');
	}
	for (const other of [
		`${LAUNCHER}/a/Package.swift`,
		`${LAUNCHER}/Package.swiftx`,
		`${LAUNCHER}/xPackage.swift`
	]) {
		state.others = [other];
		assert.equal(lease.sourceReceipt(root, EPOCH).schema, 1, other);
	}
	state.others = [];
	const tracked = state.tracked;
	state.tracked = tracked.filter((file) => file !== EXTRA[0]);
	refused('untracked ' + EXTRA[0]);
	state.tracked = tracked;
});

test('the inventory is bounded between one and 4096 files', (t) => {
	const { root, state } = checkout(t);
	const tracked = state.tracked;
	const fill = (total) => {
		const names = [];
		for (let i = 0; names.length + EXTRA.length + 2 < total; i++) names.push(`${LAUNCHER}/f/${i}`);
		state.tracked = [...tracked, ...names];
		return names;
	};
	for (const name of fill(4096)) h.write(root, name, '');
	assert.equal(Object.keys(lease.sourceReceipt(root, EPOCH).sources).length, 4096);
	fill(4097);
	assert.throws(() => lease.sourceReceipt(root, EPOCH), {
		message: 'Lease silence source inventory refused.'
	});
});

test('compiler inputs are bounded stable regular files, read to their end', (t) => {
	const { root, state } = checkout(t);
	const tracked = state.tracked;
	r.boundedReader(
		t,
		(file) => {
			const relative = `${LAUNCHER}/probe`;
			const target = path.join(root, relative);
			fs.rmSync(target, { force: true });
			state.tracked = [...tracked, relative];
			// The receipt names `target`; redirect it to the file under probe.
			const openSync = fs.openSync;
			const lstatSync = fs.lstatSync;
			fs.openSync = (name, ...rest) => openSync.call(fs, name === target ? file : name, ...rest);
			fs.lstatSync = (name, ...rest) => lstatSync.call(fs, name === target ? file : name, ...rest);
			try {
				lease.sourceReceipt(root, EPOCH);
				return true;
			} catch {
				return false;
			} finally {
				fs.openSync = openSync;
				fs.lstatSync = lstatSync;
			}
		},
		1048576,
		// The receipt refuses every Windows host, so that branch is unreachable here.
		{ utf8: false, windows: false }
	);
});

test('a compiler input read in pieces is hashed whole', (t) => {
	const { root } = checkout(t);
	const whole = lease.sourceReceipt(root, EPOCH);
	const read = fs.readSync;
	const mock = t.mock.method(fs, 'readSync', (fd, buffer, offset, length, position) =>
		read.call(fs, fd, buffer, offset, Math.min(length, 7000), position)
	);
	assert.deepEqual(lease.sourceReceipt(root, EPOCH), whole);
	mock.mock.restore();
});

const REFUSED =
	'LEASE_SILENCE_XCTEST refused; native Karabiner and user incident remain unqualified.';

test('begin and judge write private receipts', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const epoch = [r.CANDIDATE, '7', '2', 'arm64'];
	const before = out + '/before';
	assert.equal(lease.main(['begin', ...epoch, before], root), 0);
	const receipt = lease.sourceReceipt(root, EPOCH);
	assert.equal(fs.readFileSync(before, 'utf8'), JSON.stringify(receipt, null, 2) + '\n');
	assert.equal(fs.statSync(before).mode & 0o777, 0o600);
	assert.equal(lease.main(['begin', ...epoch, before], root), 1);
	const log = h.write(out, 'log', h.text(PASSING()));
	const zero = h.write(out, 'status', '0\n');
	const result = out + '/result';
	const args = ['judge', log, zero, '0', '0', ...epoch, before, result];
	assert.equal(lease.main(args, root), 0);
	assert.equal(
		fs.readFileSync(result, 'utf8'),
		JSON.stringify(
			{ ...lease.evaluateDirect(h.text(PASSING()), 0, 0, 0), source: receipt },
			null,
			2
		) + '\n'
	);
	assert.equal(fs.statSync(result).mode & 0o777, 0o600);
	assert.equal(lease.main(args, root), 1, 'never overwrites');
	const one = h.write(out, 'one', '1\n');
	const failed = ['judge', log, one, '0', '0', ...epoch, before, out + '/failed'];
	assert.equal(lease.main(failed, root), 1);
	assert.equal(JSON.parse(fs.readFileSync(out + '/failed', 'utf8')).swift_status, 1);
	assert.deepEqual(lines.log, [
		'LEASE_SILENCE_XCTEST complete=true cases=1/1 user_exit73_resolved=false',
		'LEASE_SILENCE_XCTEST complete=false cases=1/1 user_exit73_resolved=false'
	]);
	assert.deepEqual(lines.error, [REFUSED, REFUSED]);
});

test('main refuses other shapes, a changed source and oversized captures', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const epoch = [r.CANDIDATE, '7', '2', 'arm64'];
	const before = out + '/before';
	lease.main(['begin', ...epoch, before], root);
	const log = h.write(out, 'log', h.text(PASSING()));
	const zero = h.write(out, 'status', '0\n');
	const args = (changes = {}) => {
		const list = ['judge', log, zero, '0', '0', ...epoch, before, out + '/v'];
		for (const [index, value] of Object.entries(changes)) list[index] = value;
		return list;
	};
	for (const bad of [
		[],
		['begin', ...epoch],
		['begin', ...epoch, out + '/a', 'x'],
		['x', ...epoch, out + '/a'],
		args().slice(0, 10),
		[...args(), 'x'],
		args({ 0: 'x' }),
		args({ 2: h.write(out, 'long', '255\n ') }),
		args({ 1: h.write(out, 'big', Buffer.alloc(16777217, 'a')) })
	])
		assert.equal(lease.main(bad, root), 1, bad.join(' ').slice(0, 200));
	const text = fs.readFileSync(before, 'utf8');
	const pad = (size) => h.write(out, 'p' + size, text + ' '.repeat(size - Buffer.byteLength(text)));
	assert.equal(lease.main(args({ 9: pad(1048577) }), root), 1);
	assert(!fs.existsSync(out + '/v') && !fs.existsSync(out + '/a'));
	assert.equal(lease.main(args({ 9: pad(1048576) }), root), 0);
	fs.writeFileSync(path.join(root, EXTRA[0]), 'changed\n');
	assert.equal(lease.main(args({ 10: out + '/w' }), root), 1);
	assert(!fs.existsSync(out + '/w'));
	assert.equal(lines.error.length, 11);
});

test('the command line hands its arguments to main over its own checkout', (t) => {
	const probe = require.resolve('./lib/git-probe.cjs');
	const host = h.write(
		h.tmp(t),
		'host.cjs',
		"Object.defineProperty(process, 'platform', { value: 'darwin' });\n" +
			"Object.defineProperty(process, 'arch', { value: 'arm64' });\n"
	);
	const result = h.cli(
		'lease_silence_xctest_evidence.cjs',
		['begin', r.CANDIDATE, '7', '2', 'arm64', 'never'],
		{
			preload: [probe, host],
			env: {
				RUNNER_ARCH: 'ARM64',
				GITHUB_ACTIONS: 'true',
				GITHUB_EVENT_NAME: 'workflow_dispatch',
				ERGOPTI_DEV_RELEASE_RELEASE: 'false',
				GITHUB_SHA: r.CANDIDATE,
				GITHUB_RUN_ID: '7',
				GITHUB_RUN_ATTEMPT: '2'
			}
		}
	);
	assert.equal(result.status, 1);
	assert.equal(result.stdout, `PROBE git rev-parse in ${REPO}\n`);
	assert.equal(result.stderr, REFUSED + '\n');
});

test('a repeated defect is named once', () => {
	const lines = replaced(6, ' Executed 2 tests');
	lines.splice(8, 1, ' Executed 3 tests');
	assert.deepEqual(errors(lines), ['summary']);
});

test('the duration comes only from a whole case frame', () => {
	const line = `Test Suite x Test Case '${NAME}' passed (18 seconds).`;
	const result = judge(replaced(4, line));
	assert.deepEqual(result.errors, ['test-frame', 'native-duration', 'incomplete']);
	assert.equal(result.case_duration_seconds, null);
});

test('a refused compiler input says why', (t) => {
	const { root } = checkout(t);
	const file = path.join(root, EXTRA[0]);
	fs.writeFileSync(file, Buffer.alloc(1048577));
	assert.throws(() => lease.sourceReceipt(root, EPOCH), {
		message: 'Lease silence compiler input refused.'
	});
	fs.writeFileSync(file, 'x\n');
	const stat = fs.fstatSync;
	let n = 0;
	t.mock.method(fs, 'fstatSync', (fd) => {
		const result = stat.call(fs, fd);
		if (n++ === 1) result.mtimeMs += 1;
		return result;
	});
	assert.throws(() => lease.sourceReceipt(root, EPOCH), {
		message: 'Lease silence compiler input changed.'
	});
});
