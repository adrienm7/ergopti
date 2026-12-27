// tools/test/mutation/tools/diagnostics/item36-repeated-case.test.js

/**
 * ==============================================================================
 * MODULE: Item 36 Repeated Case Tests
 * DESCRIPTION: A case that runs twice is refused both as a second start and as a
 * second completion by item36_xctest_evidence.cjs.
 * ==============================================================================
 */

import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const { insert, A, B, started, passed } = require('./lib/item36.cjs');

test('a case run twice names both the second start and the second end', () => {
	assert.deepEqual(insert(started(B), started(A), passed(A)), ['start', 'terminal']);
});
