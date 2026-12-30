// tools/test/ci_readers/scratch_copies.test.cjs

/**
 * ==============================================================================
 * MODULE: Scratch Copies Tests
 * DESCRIPTION:
 * lib/scratch-copies.cjs removes the copies a test made and keeps the files beside them. A
 * folder a just ended program still holds is tried again.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { discardCopies } = require('../lib/scratch-copies.cjs');

test('each named copy is removed whole, an absent one is no error, a held one is tried again', () => {
	const kept = fs.rmSync;
	const removed = [];
	fs.rmSync = (...args) => removed.push(args);
	try {
		discardCopies(path.join('a', 'scratch'), ['one', 'two']);
	} finally {
		fs.rmSync = kept;
	}
	const options = { recursive: true, force: true, maxRetries: 5 };
	assert.deepEqual(removed, [
		[path.join('a', 'scratch', 'one'), options],
		[path.join('a', 'scratch', 'two'), options]
	]);
});
