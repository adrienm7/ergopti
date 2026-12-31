// tools/test/ci_readers/ahk_suite_empty_plan.test.cjs

/**
 * ==============================================================================
 * MODULE: Empty AutoHotkey Plan Tests
 * DESCRIPTION:
 * A transcript that plans no test and runs none agrees with itself, and proves nothing:
 * validate-ahk-suite-manifest.cjs once called it complete.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { validateAhkSuiteManifest } = require('../validate-ahk-suite-manifest.cjs');

test('a plan of no test is not a complete run', () => {
	const manifest = validateAhkSuiteManifest('1..0\n# 0 passed, 0 failed.\n');
	assert.equal(manifest.complete, false);
	assert.deepEqual(manifest.errors, ['The TAP plan holds no test.']);
});

test('a plan of one test that ran is complete', () => {
	const source = '1..1\nRUNNING 1/1 - a case\nok 1 - a case\n# 1 passed, 0 failed.\n';
	assert.deepEqual(validateAhkSuiteManifest(source).errors, []);
});
