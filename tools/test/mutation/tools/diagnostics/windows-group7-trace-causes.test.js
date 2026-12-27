// tools/test/mutation/tools/diagnostics/windows-group7-trace-causes.test.js

/**
 * ==============================================================================
 * MODULE: Windows Hook Trace Refusal Cause Tests
 * DESCRIPTION: The cause windows_group7_trace.cjs names for a nested record and
 * for a native page holding a single edge.
 * ==============================================================================
 */

import test from 'node:test';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { refused } = require('./lib/trace.cjs');

test('a nested record is refused as repeating a field', () => {
	refused((p) => (p.start.schema = { nested: 1 }), /Duplicate trace field/);
});

test('a page of one edge is refused for the missing edge of its case', () => {
	refused((p) => {
		p.native = [p.native[0]];
		p.page.stored = p.page.page_count = 1;
		p.page.attempted = p.page.last_sequence = '1';
	}, /Missing or duplicate actual native edges/);
});
