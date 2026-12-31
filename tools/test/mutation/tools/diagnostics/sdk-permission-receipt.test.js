// tools/test/mutation/tools/diagnostics/sdk-permission-receipt.test.js

/**
 * ==============================================================================
 * MODULE: SDK Permission Receipt Tests
 * DESCRIPTION: The receipts, bounded reader and command line of
 * sdk_permission_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { rel } = require('#paths');
const r = require('./lib/repo.cjs');
const { checkout } = require('./lib/repo-scoped.cjs');
const {
	sdk,
	PASSING,
	judge,
	errors,
	TEST_FILE,
	WORKER_FILE,
	REPO,
	SOURCE,
	WORKER
} = require('./lib/sdk.cjs');

const EXTRA = [
	rel('github.workflows', 'ci-macos.yml'),
	rel('tools.test', 'test-macos-swift-launcher-ci.cjs'),
	rel('tools.test', 'test-macos-native-selectors.cjs')
];
const OWN = rel('tools', 'diagnostics', 'macos/xctest/sdk_permission_xctest_evidence.cjs');

/** A clean checkout with the real observation sources, on a chosen host. */
function make(t, env = {}) {
	const repository = checkout(t, [...EXTRA, OWN], { [TEST_FILE]: SOURCE, [WORKER_FILE]: WORKER });
	h.patch(t, process.env, {
		GITHUB_ACTIONS: 'true',
		GITHUB_RUN_ID: '12',
		GITHUB_RUN_ATTEMPT: '3',
		GITHUB_SHA: r.CANDIDATE,
		...env
	});
	return repository;
}

test('the receipt binds the run, the pipeline files and the native sources', (t) => {
	const { root, calls } = make(t);
	const receipt = sdk.sourceReceipt(root, r.CANDIDATE);
	const { sources, ...rest } = receipt;
	assert.deepEqual(rest, {
		schema: 1,
		scope: 'native-test-product-sdk-permission-metadata-only',
		candidate: r.CANDIDATE,
		run: { id: '12', attempt: '3' }
	});
	for (const file of [...EXTRA, OWN, TEST_FILE, WORKER_FILE])
		assert.equal(sources[file], r.hashes(root, [file])[file], file);
	const unmatched = calls.filter((call) => call.args.includes('--error-unmatch'));
	assert.deepEqual(
		unmatched.map((call) => call.args),
		EXTRA.map((file) => ['ls-files', '--error-unmatch', '--', file])
	);
	for (const call of unmatched) assert.deepEqual(call.options, { cwd: root, stdio: 'pipe' });
});

test('outside the workflow there is no run identity', (t) => {
	const { root } = make(t, { GITHUB_ACTIONS: 'false', GITHUB_RUN_ID: undefined });
	assert.equal(sdk.sourceReceipt(root, r.CANDIDATE).run, null);
});

test('a workflow needs canonical run identities', (t) => {
	const { root } = make(t);
	for (const [key, value] of [
		['GITHUB_RUN_ID', undefined],
		['GITHUB_RUN_ID', '0'],
		['GITHUB_RUN_ID', 'x1'],
		['GITHUB_RUN_ID', '1x'],
		['GITHUB_RUN_ATTEMPT', undefined],
		['GITHUB_RUN_ATTEMPT', '0'],
		['GITHUB_RUN_ATTEMPT', 'x1'],
		['GITHUB_RUN_ATTEMPT', '1x']
	]) {
		const saved = process.env[key];
		if (value === undefined) delete process.env[key];
		else process.env[key] = value;
		assert.throws(() => sdk.sourceReceipt(root, r.CANDIDATE), {
			message: 'SDK observation run identity unavailable.'
		});
		process.env[key] = saved;
	}
	process.env.GITHUB_RUN_ID = '105';
	assert.equal(sdk.sourceReceipt(root, r.CANDIDATE).run.id, '105');
});

test('the receipt refuses missing sources and oversized pipeline files', (t) => {
	const { root, state } = make(t);
	const refused = (message) =>
		assert.throws(() => sdk.sourceReceipt(root, r.CANDIDATE), { message });
	const tracked = state.tracked;
	const without = (file) => (state.tracked = tracked.filter((other) => other !== file));
	without(EXTRA[0]);
	refused('untracked ' + EXTRA[0]);
	without(TEST_FILE);
	refused('SDK observation source unavailable.');
	without(OWN);
	refused('SDK observation source unavailable.');
	without(WORKER_FILE);
	refused('SDK worker source unavailable.');
	state.tracked = tracked;
	const workflow = path.join(root, EXTRA[0]);
	fs.writeFileSync(workflow, Buffer.alloc(1048577, 'a'));
	refused('Unadmitted SDK observation capture.');
	fs.writeFileSync(workflow, Buffer.alloc(1048576, 'a'));
	assert(sdk.sourceReceipt(root, r.CANDIDATE));
	for (const file of [TEST_FILE, WORKER_FILE]) {
		const target = path.join(root, file);
		const original = fs.readFileSync(target, 'utf8');
		const pad = (size) => original + ' '.repeat(size - Buffer.byteLength(original));
		fs.writeFileSync(target, pad(1048577));
		refused('Unadmitted SDK observation capture.');
		fs.writeFileSync(target, pad(1048576));
		assert(sdk.sourceReceipt(root, r.CANDIDATE));
		fs.writeFileSync(target, original);
	}
});

test('the bounded reader admits only stable regular UTF-8 files', (t) => {
	r.boundedReader(
		t,
		(file) => {
			try {
				sdk.readBoundedRegular(file, 4096);
				return true;
			} catch {
				return false;
			}
		},
		4096
	);
});

test('a capture changed while read says so', (t) => {
	const file = h.write(h.tmp(t), 'f', 'é\n');
	assert.equal(sdk.readBoundedRegular(file, 4096), 'é\n');
	const stat = fs.fstatSync;
	let n = 0;
	t.mock.method(fs, 'fstatSync', (fd) => {
		const result = stat.call(fs, fd);
		if (n++ === 1) result.mtimeMs += 1;
		return result;
	});
	assert.throws(() => sdk.readBoundedRegular(file, 4096), {
		message: 'SDK observation capture changed.'
	});
});

test('judging requires the unchanged begin receipt', (t) => {
	const { root } = make(t);
	const before = sdk.sourceReceipt(root, r.CANDIDATE);
	const result = sdk.judge(root, r.CANDIDATE, before, h.text(PASSING()), 0, 0);
	assert.deepEqual(result, { ...judge(PASSING()), source: before });
	assert.throws(
		() => sdk.judge(root, r.CANDIDATE, { ...before, run: null }, h.text(PASSING()), 0, 0),
		{ message: 'SDK observation source changed.' }
	);
});

const REFUSED =
	'::error::SDK permission observation refused; no catalogue or other principal is qualified.';

test('main receives on macOS inside the workflow only', (t) => {
	const { root } = make(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	h.patch(t, process, { platform: 'darwin' });
	const before = out + '/before';
	const begin = ['begin', r.CANDIDATE, before];
	for (const [object, key, value] of [
		[process, 'platform', 'linux'],
		[process.env, 'GITHUB_ACTIONS', 'false'],
		[process.env, 'GITHUB_SHA', 'd'.repeat(40)]
	]) {
		const saved = object[key];
		const set = (v) =>
			object === process.env
				? (process.env[key] = v)
				: Object.defineProperty(process, key, { value: v, configurable: true });
		set(value);
		assert.equal(sdk.main(begin, root), 1, key);
		set(saved);
	}
	assert(!fs.existsSync(before));
	assert.equal(sdk.main(begin, root), 0);
	const receipt = sdk.sourceReceipt(root, r.CANDIDATE);
	assert.equal(fs.readFileSync(before, 'utf8'), JSON.stringify(receipt, null, '\t') + '\n');
	assert.equal(fs.statSync(before).mode & 0o777, 0o600);
	assert.equal(sdk.main(begin, root), 1, 'never overwrites');
	const log = h.write(out, 'log', h.text(PASSING()));
	const result = out + '/result';
	const args = ['judge', log, '0', '0', r.CANDIDATE, before, result];
	assert.equal(sdk.main(args, root), 0);
	assert.equal(
		fs.readFileSync(result, 'utf8'),
		JSON.stringify({ ...judge(PASSING()), source: receipt }, null, '\t') + '\n'
	);
	assert.equal(fs.statSync(result).mode & 0o777, 0o600);
	assert.equal(sdk.main(args, root), 1);
	const bad = h.write(out, 'bad', h.text(PASSING('x')));
	const refused = ['judge', bad, '2', '3', r.CANDIDATE, before, out + '/r2'];
	assert.equal(sdk.main(refused, root), 1);
	const notice = (tail) => `::notice title=SDK permission metadata::${tail}`;
	assert.deepEqual(lines.log, [
		notice(
			`complete=true caller=native-test-product catalogue_qualified=false candidate=${r.CANDIDATE}` +
				' script_status=0 capture_status=0 osstatus=-1744 errors=none'
		),
		notice(
			`complete=false caller=native-test-product catalogue_qualified=false candidate=${r.CANDIDATE}` +
				' script_status=2 capture_status=3 osstatus=unavailable' +
				' errors=unadmitted-sdk-marker,incomplete,pipeline'
		)
	]);
});

test('main refuses other shapes and unbounded captures', (t) => {
	const { root } = make(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	h.patch(t, process, { platform: 'darwin' });
	const before = out + '/before';
	sdk.main(['begin', r.CANDIDATE, before], root);
	const body_ = h.text(PASSING());
	const log = h.write(out, 'log', body_);
	const good = ['judge', log, '0', '0', r.CANDIDATE, before, out + '/v'];
	for (const args of [
		['begin', r.CANDIDATE],
		['begin', r.CANDIDATE, out + '/a', 'x'],
		good.slice(0, 6),
		[...good, 'x'],
		['x', ...good.slice(1)]
	])
		assert.equal(sdk.main(args, root), 1, args.join(' '));
	assert(!fs.existsSync(out + '/a') && !fs.existsSync(out + '/v'));
	const judged = (transcript, receipt, name) =>
		sdk.main(['judge', transcript, '0', '0', r.CANDIDATE, receipt, out + '/' + name], root);
	r.captureBounds(out, before, body_, judged);
	assert(!fs.existsSync(out + '/c') && !fs.existsSync(out + '/f'));
	assert.equal(lines.error[0], REFUSED);
});

test('main defaults to the checkout that holds the reader', (t) => {
	const { calls } = make(t);
	h.consoleLines(t);
	h.patch(t, process, { platform: 'darwin' });
	sdk.main(['begin', r.CANDIDATE, h.tmp(t) + '/x']);
	assert.equal(calls[0].options.cwd, REPO);
});

test('the command line hands its arguments to main and exits with the verdict', (t) => {
	const probe = require.resolve('./lib/git-probe.cjs');
	const host = h.write(
		h.tmp(t),
		'host.cjs',
		"Object.defineProperty(process, 'platform', { value: 'darwin' });\n"
	);
	const result = h.cli(
		'macos/xctest/sdk_permission_xctest_evidence.cjs',
		['begin', r.CANDIDATE, 'never'],
		{
			preload: [probe, host],
			env: { GITHUB_ACTIONS: 'true', GITHUB_SHA: r.CANDIDATE }
		}
	);
	assert.equal(result.status, 1);
	assert.equal(result.stdout, `PROBE git rev-parse in ${REPO}\n`);
	assert.equal(result.stderr, REFUSED + '\n');
});
