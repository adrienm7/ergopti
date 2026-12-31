// tools/test/mutation/tools/ci/python-tests-packages.test.js

/**
 * ==============================================================================
 * MODULE: Python Tests Packages Tests
 * DESCRIPTION:
 * Runs run-python-tests.cjs ({tools.test}) on one real test file with a module of
 * others that Python cannot find, as on a computer and as in CI.
 *
 * ROOT CAUSE ENCODED:
 * Twelve files were said not to run and the check stayed green: in CI, nobody
 * reads the output of a green check, so these tests judged nothing there.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { parse } from 'smol-toml';

import repoPaths from '../../../../lib/repo-paths.cjs';

const RUNNER = repoPaths.abs('tools.test', 'run-python-tests.cjs');
/** The one file whose name holds this imports requests, and tests a command of the AI package. */
const NEEDS_REQUESTS = 'test_generate_models_entry_mutation';

/** Runs the command; its exit code and what it said. */
function run(args, env = {}) {
	const { status, stdout, stderr } = spawnSync(process.execPath, [RUNNER, ...args], {
		encoding: 'utf8',
		env: { ...process.env, CI: '', ...env }
	});
	return { status, stdout, stderr };
}

test('a missing package names the file on a computer and is red in CI', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'python-packages-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const missing = `raise ModuleNotFoundError("No module named 'requests'")\n`;
	fs.writeFileSync(path.join(folder, 'requests.py'), missing);
	const env = { PYTHONPATH: folder };
	const computer = run(['rest', NEEDS_REQUESTS], env);
	assert.match(
		computer.stdout,
		/NOT RUN, a package is missing: \S+\/test_generate_models_entry_mutation\.py \(requests\)/
	);
	assert.match(computer.stdout, /^0 of 1 Python test files pass \(rest\)\.$/m);
	assert.equal(computer.status, 0, computer.stderr);
	const ci = run(['rest', NEEDS_REQUESTS], { ...env, CI: 'true' });
	assert.equal(ci.status, 1);
	assert.equal(ci.stdout, computer.stdout, 'the red run names the file too');
});

test('a test whose name Python cannot import is run too', () => {
	const { status, stdout } = run(['rest', 'rebuild-sqlite-bridge']);
	assert.match(stdout, /^1 of 1 Python test files pass \(rest\)\.$/m);
	assert.equal(status, 0);
});

test('the pins given to pip are those of the lock file', () => {
	const { status, stdout } = run(['--packages']);
	assert.equal(status, 0);
	const lock = parse(fs.readFileSync(path.join(repoPaths.REPO_ROOT, 'uv.lock'), 'utf8')).package;
	const pins = stdout.trim().split(' ');
	assert.deepEqual(
		pins.map((pin) => pin.split('==')[0]),
		['lxml', 'pillow', 'requests']
	);
	for (const pin of pins) {
		const [name, version] = pin.split('==');
		assert.equal(lock.find((one) => one.name === name).version, version);
	}
});
