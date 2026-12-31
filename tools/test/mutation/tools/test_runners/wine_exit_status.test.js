// tools/test/mutation/tools/test_runners/wine_exit_status.test.js

/**
 * ==============================================================================
 * MODULE: How A Process Of The Windows Suite Ended
 * DESCRIPTION:
 * A process whose tests all passed and that then failed, or never ended, is red.
 *
 * ROOT CAUSE ENCODED:
 * Only a test without a result was looked at. A process that printed every result,
 * then crashed, refused its own report (« not ok 0 ») or hung, was counted green.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const { sortBatch } = require('../../../lib/wine-batch-results.cjs');

const result = (file, status) => ({ file, test: `of ${file}`, status, detail: '', ms: 1 });
const PASSED = ['a', 'b', 'c'].map((name) => result(`unit/${name}.ahk`, 'pass'));
const BATCH = PASSED.map(({ file }) => file);
const ended = (how) => ({
	tests: PASSED,
	empty: false,
	status: 0,
	stopped: null,
	output: 'last words',
	...how
});

test('a process that ends well after its last test leaves its results as they are', () => {
	const { complete, lost, culprit } = sortBatch(BATCH, ended({}));
	assert.deepEqual([complete, lost, culprit], [PASSED, [], null]);
});

test('a failed test explains the exit status of its process', () => {
	const tests = [PASSED[0], result('unit/b.ahk', 'fail'), PASSED[2]];
	assert.deepEqual(sortBatch(BATCH, ended({ tests, status: 1 })).complete, tests);
});

for (const [what, how, reason] of [
	['exits 1 without a failed test', { status: 1 }, /exited 1 .*last words/s],
	['crashes', { status: 3221225477 }, /exited 3221225477/],
	['never ends', { status: null, stopped: 'stall' }, /^no progress for 200 s$/]
])
	test(`a process that ${what} after its last test is red`, () => {
		const { complete, lost } = sortBatch(BATCH, ended(how));
		assert.deepEqual(lost, []);
		assert.deepEqual(complete.slice(0, 3), PASSED, 'its results are kept');
		assert.equal(complete.length, 4);
		const { file, test: name, status, detail, ms } = complete[3];
		assert.deepEqual(
			[file, name, status, ms],
			['unit/c.ahk', '(end of the process)', 'abort', null]
		);
		assert.match(detail, reason);
	});

test('a failed test does not explain a crash', () => {
	const tests = [PASSED[0], result('unit/b.ahk', 'fail')];
	assert.equal(sortBatch(BATCH, ended({ tests, status: 5 })).complete.length, 3);
});

test('the budget ending a process that had printed every result is no failure', () => {
	assert.deepEqual(sortBatch(BATCH, ended({ status: null, stopped: 'budget' })).complete, PASSED);
});

test('a process of one test is judged at its end too', () => {
	const { complete } = sortBatch(['unit/a.ahk'], ended({ tests: [PASSED[0]], status: 1 }));
	assert.equal(complete.length, 2);
});
