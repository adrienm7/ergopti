// tools/test/mutation/tools/diagnostics/windows-group7-trace-flags.test.js

/**
 * ==============================================================================
 * MODULE: Windows Hook Trace Flag Tests
 * DESCRIPTION: windows_group7_trace.cjs judges the injection and release bits of
 * a native keyboard entry and no other bit.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { read } = require('./lib/trace.cjs');

const EXTENDED_KEY = 0x01;

test('the extended key bit changes neither trust nor direction', () => {
	const evidence = read((p) => p.native.forEach((row) => (row.flags |= EXTENDED_KEY)));
	assert.equal(evidence.native_observations[0].flags, 0x11);
	assert.equal(evidence.native_observations[1].flags, 0x91);
});
