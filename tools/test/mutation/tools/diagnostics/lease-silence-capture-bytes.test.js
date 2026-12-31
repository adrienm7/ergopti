// tools/test/mutation/tools/diagnostics/lease-silence-capture-bytes.test.js

/**
 * ==============================================================================
 * MODULE: Lease Silence Capture Byte Tests
 * DESCRIPTION: A status file longer than the longest status is refused, even
 * when the extra bytes are a mark the decoder would drop.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const h = require('./lib/harness.cjs');
const r = require('./lib/repo.cjs');
const { METHOD, checkout } = require('./lib/lease-checkout.cjs');
const lease = h.fresh('macos/xctest/lease_silence_xctest_evidence.cjs');

const EPOCH = { candidate: r.CANDIDATE, run_id: '7', run_attempt: '2', architecture: 'arm64' };

test('a status file carrying a byte order mark exceeds its bound', (t) => {
	const { root } = checkout(t);
	const out = h.tmp(t);
	h.consoleLines(t);
	const epoch = [r.CANDIDATE, '7', '2', 'arm64'];
	const before = out + '/before';
	assert.equal(lease.main(['begin', ...epoch, before], root), 0);
	const log = h.write(
		out,
		'log',
		h.text(h.run({ KarabinerLeaseWorkerTests: [METHOD] }, { seconds: '17.752' }))
	);
	// Three mark bytes, a digit and a newline: one byte more than « 255 ».
	const marked = h.write(out, 'status', '\uFEFF0\n');
	const result = out + '/result';
	assert.equal(lease.main(['judge', log, marked, '0', '0', ...epoch, before, result], root), 1);
	assert(!fs.existsSync(result));
});
