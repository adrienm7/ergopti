// tools/test/mutation/tools/test_runners/wine_retry_evidence.test.js

/**
 * ==============================================================================
 * MODULE: What Excuses A Red Under Wine
 * DESCRIPTION:
 * A red of the Windows suite is excused as « passed alone » only by a second run
 * that ran it and saw it pass.
 *
 * ROOT CAUSE ENCODED:
 * The second run excused every red it did not repeat. One that did not load, that
 * the time budget cut short or that never reached the test repeats none of them:
 * the red was called passed and the push went on.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const ledger = require('../../../lib/ahk-wine-ledger.cjs');

const FILE = 'unit/a.ahk';
const result = (status, name = 'typed') => ({ file: FILE, test: name, status, detail: '' });
const report = (found) => ({
	loadFailures: [],
	tests: [],
	notRun: [],
	unlisted: [],
	listed: [],
	stale: [],
	...found
});
const RED = report({ tests: [result('fail')], unlisted: [result('fail')] });
const STALE = report({ tests: [result('pass')], stale: [result('pass')] });
const greenBase = () => report({ tests: [result('pass')] });

/** The verdict on a red whose second run gave this report. */
const judged = (again, first = RED, baseline = greenBase) =>
	ledger.classifyRed(first, { retry: () => again, baseline });

for (const [what, again] of [
	['did not load', { loadFailures: [{ file: 'tests/run_all.ahk', output: 'x' }] }],
	['was cut short by its budget', { notRun: [FILE] }],
	['ran another test of the file only', { tests: [result('pass', 'other')] }],
	['could not execute the test', { tests: [result('skip')] }]
])
	test(`a second run that ${what} excuses no red`, () => {
		const verdict = judged(report(again));
		assert.deepEqual(verdict.blocking, [`${FILE} - typed`]);
		assert.deepEqual(verdict.passedAlone, []);
	});

test('a second run that saw the test pass excuses it', () => {
	const verdict = judged(report({ tests: [result('pass')] }), RED, () => assert.fail('not asked'));
	assert.deepEqual([verdict.blocking, verdict.passedAlone], [[], [`${FILE} - typed`]]);
});

test('a test red alone for the listed cause only is excused by the ledger', () => {
	const again = { tests: [result('fail')], listed: [{ ...result('fail'), cause: 'x' }] };
	assert.deepEqual(judged(report(again)).passedAlone, [`${FILE} - typed`]);
});

test('a stale entry a second run says nothing of still blocks', () => {
	const verdict = judged(report({ notRun: [FILE] }), STALE);
	assert.match(verdict.blocking.join(), /typed \(passes, remove it from the ledger\)/);
	assert.deepEqual(verdict.passedAlone, []);
});

test('a stale entry whose test fails again is no longer one', () => {
	const again = { tests: [result('fail')], listed: [{ ...result('fail'), cause: 'x' }] };
	assert.deepEqual(judged(report(again), STALE).blocking, []);
});
