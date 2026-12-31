// tools/test/mutation/tools/test_runners/hs274_empty_suite.test.js

/**
 * ==============================================================================
 * MODULE: An HS-274 Suite That Runs No Test
 * DESCRIPTION:
 * The aggregate runner asks each Python suite how many tests it ran.
 *
 * ROOT CAUSE ENCODED:
 * unittest ends with status 0 when it finds no test, or skips each of them, and
 * only from Python 3.12 on with status 5 for the first. A suite that a rename or
 * a missing base class emptied was counted among those that passed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';

const TESTS = repoPaths.rel('tools.test');
const DIAGNOSTICS = repoPaths.rel('tools', 'diagnostics');
const RUNNER = 'run-hs274-diagnostics-tests.cjs';
const RECEIPT = 'HS274_FAILURE_RECEIPT ';
const LIMIT_MS = 60000;

/** Runs the aggregate over one suite, whose Python ends with this summary and status 0. */
function aggregate(t, summary) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-hs274-empty-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const at = (...parts) => path.join(root, ...parts);
	fs.mkdirSync(at(DIAGNOSTICS), { recursive: true });
	fs.mkdirSync(at(TESTS));
	fs.copyFileSync(repoPaths.abs('tools.test', RUNNER), at(TESTS, RUNNER));
	for (const name of ['a', 'helper_environment', 'shutdown'])
		fs.writeFileSync(at(DIAGNOSTICS, `hs274_${name}_test.py`), '');
	const executable = (name, body) =>
		fs.writeFileSync(at(name), `#!${process.execPath}\n${body}`, { mode: 0o755 });
	executable('python', `process.stderr.write(${JSON.stringify(summary)});`);
	executable(
		'compiler',
		"require('node:fs').writeFileSync(process.argv.at(-1), '#!/bin/sh\\nexit 0\\n', { mode: 0o755 });"
	);
	const { status, stdout, stderr } = spawnSync(process.execPath, [at(TESTS, RUNNER)], {
		encoding: 'utf8',
		timeout: LIMIT_MS,
		env: { ...process.env, PYTHON: at('python'), CXX: at('compiler') }
	});
	const line = stderr.split('\n').find((one) => one.startsWith(RECEIPT));
	return { status, stdout, failures: line && JSON.parse(line.slice(RECEIPT.length)).failures };
}

test('a suite that ran its tests passes', (t) => {
	const { status, stdout } = aggregate(t, 'Ran 1 test in 0.001s\n\nOK\n');
	assert.equal(status, 0);
	assert.match(stdout, /All 1 HS-274 Python suites and 2 C\+\+ tests passed\./);
});

for (const [what, summary] of [
	['finds no test', 'Ran 0 tests in 0.000s\n\nOK\n'],
	['skips each of its tests', 'ss\nRan 2 tests in 0.000s\n\nOK (skipped=2)\n'],
	['says no count', '']
])
	test(`a suite that ${what} fails the aggregate`, (t) => {
		const { status, failures } = aggregate(t, summary);
		assert.equal(status, 1);
		assert.equal(failures.length, 1);
		assert.match(failures[0].label, /hs274_a_test\.py: it ran no test/);
	});
