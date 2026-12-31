// tools/test/mutation/tools/test_runners/order_culprit_repeated.test.js

/**
 * ==============================================================================
 * MODULE: A Smallest Cause Is Never Nothing
 * DESCRIPTION:
 * The search for the tests that turn another red never asks about an empty list: a
 * test red alone would then be blamed on no test at all.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { smallestCause } = require('../../../lib/order-culprit.cjs');

test('a list of alike tests is not reduced to none', async () => {
	const asked = [];
	const found = await smallestCause(['a', 'a', 'a'], async (kept) => {
		asked.push(kept.length);
		return kept.length === 3 || kept.length === 0;
	});
	assert.deepEqual(found, ['a', 'a', 'a']);
	assert.ok(!asked.includes(0));
});
