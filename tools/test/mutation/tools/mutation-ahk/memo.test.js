// tools/test/mutation/tools/mutation-ahk/memo.test.js

/**
 * ==============================================================================
 * MODULE: An Answer Worked Out Once
 * DESCRIPTION:
 * A file read, or a test run, once however many mutants ask for it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { memo } from '../../../../mutation/memo.cjs';

test('each key is asked once, even when nothing is found', () => {
	const asked = [];
	const length = memo((word) => {
		asked.push(word);
		return word === '' ? undefined : word.length;
	});
	assert.deepEqual(
		[length('one'), length(''), length('one'), length('')],
		[3, undefined, 3, undefined]
	);
	assert.deepEqual(asked, ['one', '']);
});
