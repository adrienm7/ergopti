// tools/test/mutation/tools/mutation-verdicts/cache-failures.test.js

/**
 * ==============================================================================
 * MODULE: A Cache Row That Cannot Be Read
 * DESCRIPTION:
 * A row cut short by a killed run is skipped, and any other failure to read one
 * stops the run instead of silently forgetting the verdict.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import cacheModule from '../../../../mutation/cache.cjs';

const { openCache } = cacheModule;

test('a failure other than an unfinished row is not swallowed', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cache-test-'));
	try {
		openCache(folder, 'x').set('k', 1);
		t.mock.method(JSON, 'parse', () => {
			throw new RangeError('out of memory');
		});
		assert.throws(() => openCache(folder, 'x'), { name: 'RangeError' });
	} finally {
		t.mock.restoreAll();
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
