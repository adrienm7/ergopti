// tools/test/mutation/tools/diagnostics/managed-http-pac-cli.test.js

/**
 * ==============================================================================
 * MODULE: Managed HTTP PAC Command Line Tests
 * DESCRIPTION: The narrow deferred form and the command line of
 * managed_http_pac_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const { close } = require('./lib/envelope.cjs');
const {
	EXPIRY,
	SOURCE,
	STABLE_ID,
	swift,
	pac,
	WORKERS,
	PASSING,
	judge,
	errors
} = require('./lib/managed-pac.cjs');

const admit = (mode, profile) =>
	swift.pacQualification(
		{ mode, profile_id: profile, expires_at: EXPIRY, artifact: { methods: {} } },
		{ GITHUB_SHA: SOURCE },
		new Date(0)
	);

test('a stable deferral narrows the cohort to the twelve workers', () => {
	const workers = { ManagedHTTPWorkerTests: WORKERS };
	const admission = admit('deferred', STABLE_ID);
	const result = judge(PASSING(workers), 0, 0, admission);
	assert.equal(result.cohort, 'managed-http-worker-native-pac-deferred');
	assert.equal(result.expected, 12);
	assert.equal(result.complete, true);
	assert.deepEqual(result.qualification, swift.pacQualificationDetails(admission));
	assert.equal(result.qualification.status, 'deferred');
	const short = judge(PASSING({ ManagedHTTPWorkerTests: WORKERS.slice(1) }), 0, 0, admission);
	assert(short.errors.includes('exact-twelve-worker-inventory'));
	const open_ = PASSING(workers).filter((line) => line !== close('ManagedHTTPWorkerTests'));
	assert(judge(open_, 0, 0, admission).errors.includes('one-complete-worker-suite'));
	for (const whole of [admit('full', STABLE_ID), admit('deferred', 'auto'), null]) {
		const other = judge(PASSING(), 0, 0, whole);
		assert.equal(other.expected, 14);
		assert.equal(other.cohort, 'managed-http-pac-wpad');
		assert.equal(other.complete, true);
	}
	// Only the narrow form publishes provenance.
	for (const whole of [admit('full', STABLE_ID), admit('deferred', 'auto')])
		assert.equal('qualification' in judge(PASSING(), 0, 0, whole), false);
});

const FAKE = require.resolve('./lib/fake-qualification.cjs');

test('the command line writes the verdict and reports it', (t) => {
	const directory = h.tmp(t);
	const log = h.write(directory, 'log', h.text(PASSING()));
	const out = directory + '/v.json';
	const good = h.cli('managed_http_pac_xctest_evidence.cjs', [log, '0', '0', out]);
	assert.equal(good.status, 0);
	assert.equal(good.stdout, 'PAC_XCTEST qualified=true cases=14/14 swift=0 capture=0\n');
	assert.equal(fs.readFileSync(out, 'utf8'), JSON.stringify(judge(PASSING()), null, 2) + '\n');
	const bad = h.cli('managed_http_pac_xctest_evidence.cjs', [log, '5', '6', out]);
	assert.equal(bad.status, 5);
	assert.equal(bad.stdout, 'PAC_XCTEST qualified=false cases=14/14 swift=5 capture=6\n');
});

test('the command line reads the optional receipt and never qualifies a deferral', (t) => {
	const directory = h.tmp(t);
	const workers = { ManagedHTTPWorkerTests: WORKERS };
	const log = h.write(directory, 'log', h.text(PASSING(workers)));
	const receipt = h.write(
		directory,
		'receipt',
		JSON.stringify({
			mode: 'deferred',
			profile_id: STABLE_ID,
			expires_at: EXPIRY,
			artifact: { methods: {} }
		})
	);
	const options = {
		preload: [FAKE],
		env: { DIAG_FAKE_QUALIFICATION: '{"owned":null}', GITHUB_SHA: SOURCE }
	};
	const args = [log, '0', '0', directory + '/v', '--pac-qualification-receipt', receipt];
	const result = h.cli('managed_http_pac_xctest_evidence.cjs', args, options);
	assert.equal(result.status, 0, result.stderr);
	assert.equal(result.stdout, 'PAC_XCTEST qualified=false cases=12/12 swift=0 capture=0\n');
});

test('the command line refuses other argument shapes', (t) => {
	const directory = h.tmp(t);
	const log = h.write(directory, 'log', h.text(PASSING()));
	const four = [log, '0', '0', directory + '/v'];
	for (const args of [
		four.slice(0, 3),
		[...four, 'x'],
		[...four, '--other', log],
		[...four, '--pac-qualification-receipt'],
		[...four, '--pac-qualification-receipt', log, 'x']
	]) {
		const result = h.cli('managed_http_pac_xctest_evidence.cjs', args);
		assert.equal(result.status, 1, args.join(' '));
		assert.match(
			result.stderr,
			/^Error: Exact native PAC transcript and pipeline statuses required\./m
		);
		assert(!fs.existsSync(directory + '/v'));
	}
});
