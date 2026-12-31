// tools/test/ci_readers/unstable_gaps.test.cjs

/**
 * ==============================================================================
 * MODULE: Unstable Test Detector Gaps Tests
 * DESCRIPTION:
 * What find-unstable-tests.cjs let through: a line below one that excuses itself, and a
 * folder of tests that moved, whose absence only lowered the counts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { APP_ID, rel } = require('../../lib/repo-paths.cjs');
const { plant } = require('./support/unstable_tree.cjs');
const { findingsOf } = require('../find-unstable-tests.cjs');

const lines = (language, ...source) =>
	findingsOf(source.join('\n'), language).map(({ line }) => line);

test('a reason at the end of a line of code excuses that line alone', () => {
	const sleep = '\tSleep(500)';
	assert.deepEqual(lines('ahk', `${sleep} ; host-bound: the driver's own timer`, sleep), [2]);
	assert.deepEqual(lines('ahk', "\t; host-bound: the driver's own timer", sleep), []);
	assert.deepEqual(
		lines('lua', 'os.execute("sleep 1") -- host-bound: the shell', 'os.execute("sleep 1")'),
		[2]
	);
	assert.deepEqual(lines('lua', '-- host-bound: the shell', 'os.execute("sleep 1")'), []);
	const wait = 'const x = Math.random();';
	assert.deepEqual(lines('js', `${wait} // host-bound: a draw`, wait), [2]);
	for (const comment of [
		'// host-bound: a draw',
		' * host-bound: a draw',
		'/* host-bound: a draw */'
	])
		assert.deepEqual(lines('js', comment, wait), [], comment);
	assert.deepEqual(lines('ahk', sleep), [1]);
});

test('a folder of tests that holds nothing is refused, each by its name', () => {
	const [trees, tools] = [
		['windows', 'macos', 'linux', 'shared'].map((name) => `${rel(`${APP_ID}.${name}`)}/tests`),
		rel('tools')
	];
	for (const moved of [...trees, tools]) {
		const planted = plant({ files: {}, moved });
		try {
			assert.throws(() => planted.load().main([]), { message: `no test in ${moved}` });
		} finally {
			planted.restore();
		}
	}
});
