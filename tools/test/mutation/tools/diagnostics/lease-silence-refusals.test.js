// tools/test/mutation/tools/diagnostics/lease-silence-refusals.test.js

/**
 * ==============================================================================
 * MODULE: Lease Silence Refusal Tests
 * DESCRIPTION: What the source receipt and the judge command of
 * lease_silence_xctest_evidence.cjs must refuse: a changed native method, an
 * input on an unnamed volume of a Mac, and a failed wrapper status.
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
const { METHOD, TEST_FILE, WORKER_FILE, EXTRA, checkout } = require('./lib/lease-checkout.cjs');
const lease = h.fresh('macos/xctest/lease_silence_xctest_evidence.cjs');

const EPOCH = { candidate: r.CANDIDATE, run_id: '7', run_attempt: '2', architecture: 'arm64' };

test('the receipt refuses a changed native method or test-only role', (t) => {
	const { root } = checkout(t);
	for (const [file, from, message] of [
		[TEST_FILE, `\tfunc ${METHOD}(`, 'Lease silence method unavailable.'],
		[WORKER_FILE, '\tcase "lease-inner-silence":', 'Lease silence test-only role unavailable.']
	]) {
		const target = path.join(root, file);
		const original = fs.readFileSync(target, 'utf8');
		fs.writeFileSync(target, original.replace(from, '\tother'));
		assert.throws(() => lease.sourceReceipt(root, EPOCH), { message });
		fs.writeFileSync(target, original);
	}
	assert.equal(lease.sourceReceipt(root, EPOCH).schema, 1);
});

test('a Mac refuses an input whose named path reports no volume', (t) => {
	const { root } = checkout(t);
	const target = path.join(root, EXTRA[0]);
	const lstat = fs.lstatSync;
	t.mock.method(fs, 'lstatSync', (file, ...rest) => {
		const result = lstat.call(fs, file, ...rest);
		if (file === target) result.dev = 0;
		return result;
	});
	assert.throws(() => lease.sourceReceipt(root, EPOCH), {
		message: 'Lease silence compiler input refused.'
	});
});

test('judge fails on each wrapper status by itself', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	h.consoleLines(t);
	const epoch = [r.CANDIDATE, '7', '2', 'arm64'];
	const before = path.join(out, 'before');
	assert.equal(lease.main(['begin', ...epoch, before], root), 0);
	const passing = h.run({ KarabinerLeaseWorkerTests: [METHOD] }, { seconds: '17.752' });
	const log = h.write(out, 'log', h.text(passing));
	const zero = h.write(out, 'status', '0\n');
	for (const [name, script, capture] of [
		['script', '1', '0'],
		['capture', '0', '1']
	]) {
		const verdict = path.join(out, name);
		const args = ['judge', log, zero, script, capture, ...epoch, before, verdict];
		assert.equal(lease.main(args, root), 1, name);
		const written = JSON.parse(fs.readFileSync(verdict, 'utf8'));
		assert.deepEqual(
			[written.complete, written.script_status, written.capture_status],
			[false, Number(script), Number(capture)],
			name
		);
	}
});
