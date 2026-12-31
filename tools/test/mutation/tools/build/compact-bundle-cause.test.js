// tools/test/mutation/tools/build/compact-bundle-cause.test.js

/**
 * ==============================================================================
 * MODULE: Bundle Compaction Refusal Tests
 * DESCRIPTION: A source compact-bundle-sources.cjs cannot compact is named, and
 * the refusal keeps the parser's own error.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import compactor from '../../../../build/release/compact-bundle-sources.cjs';

test('a refused source names its file and keeps the cause', () => {
	assert.throws(
		() => compactor.compactSource('broken.toml', 'key = """', 'windows'),
		(error) =>
			error.message.startsWith('broken.toml: ') &&
			error.cause instanceof Error &&
			error.message === `broken.toml: ${error.cause.message}`
	);
});
