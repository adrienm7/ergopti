// tools/test/mutation/tools/diagnostics/pac-source-receipt.test.js

/**
 * ==============================================================================
 * MODULE: Native PAC Source Receipt Tests
 * DESCRIPTION: The source receipt, bounded reader and command line of native_pac_source_evidence.cjs, with a fake git.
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
const { checkout } = require('./lib/repo-scoped.cjs');
const pac = h.fresh('native_pac_source_evidence.cjs');

const CLASS = 'ManagedPACSourceTests';
const METHODS = [
	'testStrictUTF8AndBOMAdmission',
	'testStrictUTF16RejectsMalformedSurrogatesAndNUL',
	'testAuthorityScopeIncludesCanonicalSchemeHostEffectivePort',
	'testBindingEscapesRequestDataAndRefusesInvalidSource',
	'testRealPACSourceDecodersRetireEverySession',
	'testRealPACSourceStatusSizeAndEncodingRefusalsRetire',
	'testRealPACSourceRedirectsHaveFreshCredentialFreeOwners',
	'testRealPACSourceTrustAnchorsPreserveHostnameAndDowngradeRefusal',
	'testRealPACSourceDeadlineRefusesAndRetiresBeforeReplacement',
	'testOriginalLookupBudgetIncludesSettingsPreparation'
];
const NAMES = METHODS.map((m) => h.caseName(CLASS, m));
const PASSING = () => h.run({ [CLASS]: METHODS });
const judge = (lines, swift = 0, capture = 0) => pac.evaluate(h.text(lines), swift, capture);
const EXTRA = [
	'apps/ergoptia/src/_shared/core/network/data/proxy_policy.json',
	'apps/ergoptia/src/macos/tests/support/core/native_pac_source_fixture.py',
	'tools/diagnostics/native_pac_source_evidence.cjs',
	'tools/diagnostics/swift_xctest_evidence.cjs'
];
const SOURCE_FILE = `${r.TESTS}/${CLASS}.swift`;
const EPOCH = { candidate: r.CANDIDATE, run_id: '9', run_attempt: '1', architecture: 'amd64' };
const source = (t) =>
	checkout(t, EXTRA, { [SOURCE_FILE]: r.swiftClass(CLASS, [...METHODS].reverse()) });

test('the epoch is closed', () => {
	assert.deepEqual(pac.context(r.CANDIDATE, '1' + '0'.repeat(19), '999999', 'arm64'), {
		candidate: r.CANDIDATE,
		run_id: '1' + '0'.repeat(19),
		run_attempt: '999999',
		architecture: 'arm64'
	});
	assert.equal(pac.context(r.CANDIDATE, '1', '1', 'amd64').architecture, 'amd64');
	const C = r.CANDIDATE;
	for (const args of [
		['x' + C, '1', '1', 'arm64'],
		[C + 'x', '1', '1', 'arm64'],
		[C.slice(1), '1', '1', 'arm64'],
		[C, '0', '1', 'arm64'],
		[C, 'x1', '1', 'arm64'],
		[C, '1x', '1', 'arm64'],
		[C, '1' + '0'.repeat(20), '1', 'arm64'],
		[C, '1', '0', 'arm64'],
		[C, '1', 'x1', 'arm64'],
		[C, '1', '1x', 'arm64'],
		[C, '1', '1000000', 'arm64'],
		[C, '1', '1', 'x86']
	])
		assert.throws(() => pac.context(...args), { message: 'Native PAC source context refused.' });
});

test('the source receipt adds the PAC inputs to the tracked inventory', (t) => {
	const { root, state, calls } = source(t);
	const receipt = pac.sourceReceipt(root, { ...EPOCH });
	const { schema, scope, sources, ...epoch } = receipt;
	assert.deepEqual([schema, scope, epoch], [1, 'native-pac-source-only', EPOCH]);
	const expected = state.tracked.filter(
		(file) => !file.startsWith('apps/ergoptia/src/_shared/core')
	);
	for (const file of [...expected, ...EXTRA])
		if (sources[file]) assert.equal(sources[file], r.hashes(root, [file])[file], file);
	for (const file of EXTRA) assert(sources[file], file);
	assert(sources[SOURCE_FILE]);
	const tracked = calls.find((call) => call.args.includes('--error-unmatch'));
	assert.deepEqual(tracked.args, ['ls-files', '--error-unmatch', '--', ...EXTRA]);
	assert.deepEqual(tracked.options, { cwd: root, stdio: 'pipe' });
});

test('the source receipt refuses missing or drifted inputs', (t) => {
	const { root, state } = source(t);
	const refused = (message) => assert.throws(() => pac.sourceReceipt(root, EPOCH), { message });
	const tracked = state.tracked;
	state.tracked = tracked.filter((file) => file !== EXTRA[0]);
	refused('untracked ' + EXTRA[0]);
	state.tracked = tracked.filter((file) => file !== SOURCE_FILE);
	refused('Native PAC source cohort unavailable.');
	state.tracked = tracked;
	const file = path.join(root, SOURCE_FILE);
	const original = fs.readFileSync(file, 'utf8');
	for (const text of [original + 'func testExtra() {}\n', 'func testOne() {}\n']) {
		fs.writeFileSync(file, text);
		refused('Native PAC source independent inventory changed.');
	}
	fs.writeFileSync(file, original);
	const extra = path.join(root, EXTRA[1]);
	fs.rmSync(extra);
	fs.symlinkSync(file, extra);
	refused('Native PAC source input refused.');
	assert.throws(() => pac.sourceReceipt(root, { ...EPOCH, run_id: '0' }), /context refused/);
});

test('the bounded reader admits only stable regular UTF-8 files', (t) => {
	r.boundedReader(
		t,
		(file) => {
			try {
				pac.readBoundedRegular(file, 4096);
				return true;
			} catch {
				return false;
			}
		},
		4096
	);
});

test('the bounded reader returns the whole text, also when read in pieces', (t) => {
	const directory = h.tmp(t);
	const file = h.write(directory, 'f', 'héllo '.repeat(50));
	assert.equal(pac.readBoundedRegular(file, 4096), 'héllo '.repeat(50));
	const read = fs.readSync;
	const mock = t.mock.method(fs, 'readSync', (fd, buffer, offset, length, position) =>
		read.call(fs, fd, buffer, offset, Math.min(length, 7), position)
	);
	assert.equal(pac.readBoundedRegular(file, 4096), 'héllo '.repeat(50));
	mock.mock.restore();
	assert.throws(() => pac.readBoundedRegular(directory, 4096), {
		message: 'Native PAC source capture refused.'
	});
	const stats = fs.fstatSync;
	let n = 0;
	t.mock.method(fs, 'fstatSync', (fd) => {
		const stat = stats.call(fs, fd);
		if (n++ === 1) stat.mtimeMs += 1;
		return stat;
	});
	assert.throws(() => pac.readBoundedRegular(file, 4096), {
		message: 'Native PAC source capture changed.'
	});
});

const REFUSED = 'PAC_SOURCE_XCTEST refused; full package and installation remain unqualified.';

test('begin and judge write private receipts', (t) => {
	const { root } = source(t);
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const epoch = [r.CANDIDATE, '9', '1', 'amd64'];
	const before = out + '/before';
	assert.equal(pac.main(['begin', ...epoch, before], root), 0);
	const receipt = pac.sourceReceipt(root, EPOCH);
	assert.equal(fs.readFileSync(before, 'utf8'), JSON.stringify(receipt, null, 2) + '\n');
	assert.equal(fs.statSync(before).mode & 0o777, 0o600);
	assert.equal(pac.main(['begin', ...epoch, before], root), 1);
	const log = h.write(out, 'log', h.text(PASSING()));
	const result = out + '/result';
	const args = ['judge', log, '0', '0', ...epoch, before, result];
	assert.equal(pac.main(args, root), 0);
	assert.equal(
		fs.readFileSync(result, 'utf8'),
		JSON.stringify({ ...judge(PASSING()), source: receipt }, null, 2) + '\n'
	);
	assert.equal(fs.statSync(result).mode & 0o777, 0o600);
	assert.equal(pac.main(args, root), 1);
	const failed = ['judge', log, '5', '0', ...epoch, before, out + '/failed'];
	assert.equal(pac.main(failed, root), 5);
	const line = (ok) =>
		`PAC_SOURCE_XCTEST qualified=${ok} cases=10/10 candidate=${r.CANDIDATE} run=9 attempt=1 arch=amd64`;
	assert.deepEqual(lines.log, [line(true), line(false)]);
	assert.deepEqual(lines.error, [REFUSED, REFUSED]);
});

test('judge refuses a changed source and oversized captures', (t) => {
	const { root } = source(t);
	const out = h.tmp(t);
	h.consoleLines(t);
	const epoch = [r.CANDIDATE, '9', '1', 'amd64'];
	const before = out + '/before';
	pac.main(['begin', ...epoch, before], root);
	const log = h.write(out, 'log', h.text(PASSING()));
	const text = fs.readFileSync(before, 'utf8');
	const pad = (size) => h.write(out, 'p' + size, text + ' '.repeat(size - Buffer.byteLength(text)));
	const judged = (transcript, receipt, name) =>
		pac.main(['judge', transcript, '0', '0', ...epoch, receipt, out + '/' + name], root);
	assert.equal(judged(log, pad(1048576), 'a'), 0);
	assert.equal(judged(log, pad(1048577), 'b'), 1);
	const big = (size) => {
		const body = h.text(PASSING());
		return h.write(out, 't' + size, body + 'x'.repeat(size - Buffer.byteLength(body)));
	};
	assert.equal(judged(big(16777216), before, 'c'), 0);
	assert.equal(judged(big(16777217), before, 'd'), 1);
	fs.writeFileSync(path.join(root, EXTRA[0]), 'changed\n');
	assert.equal(judged(log, before, 'e'), 1);
	assert(!fs.existsSync(out + '/b') && !fs.existsSync(out + '/d') && !fs.existsSync(out + '/e'));
});

test('the transcript-only interface needs no source proof', (t) => {
	const out = h.tmp(t);
	const lines = h.consoleLines(t);
	const log = h.write(out, 'log', h.text(PASSING()));
	assert.equal(pac.main([log, '0', '0', out + '/v']), 0);
	assert.equal(
		fs.readFileSync(out + '/v', 'utf8'),
		JSON.stringify(judge(PASSING()), null, 2) + '\n'
	);
	assert.equal(pac.main([log, '2', '3', out + '/v']), 2);
	assert.deepEqual(lines.log, [
		'PAC_SOURCE_XCTEST qualified=true cases=10/10 swift=0 capture=0',
		'PAC_SOURCE_XCTEST qualified=false cases=10/10 swift=2 capture=3'
	]);
	for (const args of [
		[],
		[log, '0', '0'],
		[log, '0', '0', out + '/w', 'x'],
		['begin', r.CANDIDATE, '1', '1', 'amd64'],
		['x', r.CANDIDATE, '1', '1', 'amd64', out + '/w'],
		['x', log, '0', '0', r.CANDIDATE, '1', '1', 'amd64', log, out + '/w']
	])
		assert.equal(pac.main(args), 1, args.join(' '));
	assert(!fs.existsSync(out + '/w'));
	const huge = h.write(out, 'huge', Buffer.alloc(16777217, 'a'));
	assert.equal(pac.main([huge, '0', '0', out + '/h']), 1);
	assert(!fs.existsSync(out + '/h'));
	const exact = h.write(out, 'exact', Buffer.alloc(16777216, 'a'));
	assert.equal(pac.main([exact, '0', '0', out + '/e']), 1);
	assert(fs.existsSync(out + '/e'));
});

test('main defaults to the checkout that holds the reader', (t) => {
	const { calls } = source(t);
	h.consoleLines(t);
	pac.main(['begin', r.CANDIDATE, '1', '1', 'amd64', h.tmp(t) + '/x']);
	assert.equal(calls[0].options.cwd, path.resolve(h.TOOLS, '..'));
});

test('the command line hands its arguments to main and exits with the verdict', () => {
	const probe = require.resolve('./lib/git-probe.cjs');
	const result = h.cli(
		'native_pac_source_evidence.cjs',
		['begin', r.CANDIDATE, '1', '1', 'amd64', 'never'],
		{ preload: [probe] }
	);
	assert.equal(result.status, 1);
	assert.equal(result.stdout, `PROBE git rev-parse in ${path.resolve(h.TOOLS, '..')}\n`);
	assert.equal(result.stderr, REFUSED + '\n');
});
