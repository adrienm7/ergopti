// tools/test/mutation/tools/bench-ahk/ahk-reload-trace-later.test.js

/**
 * ==============================================================================
 * MODULE: Reload Benchmark Key Trace, What Came Later
 * DESCRIPTION:
 * Beside a lost press, dev/ahk/ahk-reload-trace.cjs shows the first thing the
 * driver did after the window around it, and nothing further.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const api = loader.load('dev/ahk/ahk-reload-trace.cjs').exports;

test('only the first of the later driver events is shown', () => {
	const trace = ['2900 7 much later', '2760 7 first after'].join('\n');
	assert.deepEqual(
		[...api.describeLosses('p 2000\np 3000\nc 3010 233', trace)],
		['0 ms  typist p\n760 ms  driver 7 first after']
	);
});
