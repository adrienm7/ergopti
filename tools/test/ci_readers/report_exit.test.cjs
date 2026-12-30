// tools/test/ci_readers/report_exit.test.cjs

/**
 * ==============================================================================
 * MODULE: Reporter Exit Tests
 * DESCRIPTION:
 * report.cjs is the gate of the Lua suites in CI: a runner that prints a failure, or
 * stops before its totals, is red whatever status it leaves. A test that called
 * os.exit(0) once ended the whole suite, and the step was green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');

const REPORTER = path.join(__dirname, '..', 'report.cjs');
const LUA_TOTALS = 'Passed tests: 1\nFailed tests: 0\n';

/** Runs the reporter over a child that prints a text and leaves a status. */
function report(output, status) {
	const child =
		'process.stdout.write(process.argv[1]); process.exitCode = Number(process.argv[2]);';
	const env = { ...process.env, GITHUB_ACTIONS: '', GITHUB_STEP_SUMMARY: '' };
	return spawnSync(
		process.execPath,
		[REPORTER, '--', process.execPath, '-e', child, output, String(status)],
		{ encoding: 'utf8', env }
	);
}

for (const [name, output] of [
	['stops before its totals', '  ok   first case\n'],
	['prints nothing', ''],
	['prints one total of two', 'Passed tests: 1\n'],
	['prints its totals twice', LUA_TOTALS + LUA_TOTALS],
	['counts a failure', 'Passed tests: 1\nFailed tests: 1\n'],
	['names a failed Lua case its totals forget', `  FAIL a case — why\n${LUA_TOTALS}`],
	['names a failed TAP case', 'not ok 1 - a case\n# 1 passed, 0 failed.\n']
])
	test(`a runner that ${name} is red, though it leaves 0`, () => {
		assert.equal(report(output, 0).status, 1);
	});

test('a whole green run stays green', () => {
	for (const output of [LUA_TOTALS, 'ok 1 - a case\n# 1 passed, 0 failed.\n'])
		assert.equal(report(output, 0).status, 0);
});

test('the status of a red runner is kept', () => {
	assert.equal(report('', 7).status, 7);
	assert.equal(report(LUA_TOTALS, 7).status, 7);
});
