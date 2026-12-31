// tools/test/ci_readers/ahk_manifest_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Manifest Edges Tests
 * DESCRIPTION:
 * The borders of the two manifest commands: what they answer to their caller, the order of
 * their arguments, and a path or a name that is not what one expects.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const test = require('node:test');
const { abs } = require('../../lib/repo-paths.cjs');
const E2e = require('../validate-ahk-e2e-manifest.cjs');
const Suite = require('../validate-ahk-suite-manifest.cjs');
const { vectors } = require(abs('ergoptia.shared', 'tests/corpus/hotstrings/matcher.cases.json'));

const COMMAND = path.join(__dirname, '..', 'validate-ahk-suite-manifest.cjs');
const RUN = '1..1\nRUNNING 1/1 - a\nok 1 - a\n# 1 passed, 0 failed.\n';

/** Writes a file of a folder that goes with the test. */
function file(t, text) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-manifest-edges-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const written = path.join(folder, 'tap.txt');
	fs.writeFileSync(written, text);
	return written;
}
/** Runs a call without its lines. */
function quietly(call) {
	const kept = console.log;
	console.log = () => {};
	try {
		return call();
	} finally {
		console.log = kept;
	}
}

test('a whole run is answered with 0', (t) => {
	const input = file(t, RUN);
	assert.equal(
		quietly(() => Suite.main(['--input', input])),
		0
	);
	const names = ['pure', 'native-edit'].flatMap((tier) =>
		vectors.map(({ id }) => `e2e[${tier}] ${id}`)
	);
	const lines = names.flatMap((name, at) => [
		`RUNNING ${at + 1}/${names.length} - ${name}`,
		`ok ${at + 1} - ${name}`
	]);
	const played = file(
		t,
		`1..${names.length}\n${lines.join('\n')}\n# ${names.length} passed, 0 failed.`
	);
	assert.equal(
		quietly(() => E2e.main(['--input', played])),
		0
	);
});

test('the manifest is written wherever its argument stands, and only when it is given', (t) => {
	const input = file(t, RUN);
	const json = path.join(path.dirname(input), 'out.json');
	assert.equal(
		quietly(() => Suite.main(['--json', json, '--input', input])),
		0
	);
	assert.equal(JSON.parse(fs.readFileSync(json, 'utf8')).complete, true);
	fs.rmSync(json);
	assert.equal(
		quietly(() => Suite.main(['--input', input, '--json'])),
		0
	);
	assert.equal(
		quietly(() => Suite.main(['--input', input])),
		0
	);
	assert.deepEqual(fs.readdirSync(path.dirname(input)), ['tap.txt']);
});

test('a test without a name that did not run is still counted apart', () => {
	const manifest = Suite.validateAhkSuiteManifest(
		`1..1\nRUNNING 1/1 - a\nok 1 - ${Suite.NOT_EXECUTED_MARKER}why\n# 0 passed, 0 failed, 1 not executed.`
	);
	assert.deepEqual(manifest.not_executed_cases, [{ index: 1, name: '', reason: 'why' }]);
	assert.deepEqual(manifest.errors, ['result ordinal 1 does not match RUNNING name "a"']);
});

test('a result that never started has no name', () => {
	const { executed } = Suite.validateAhkSuiteManifest('1..1\nok 1 - a\n# 1 passed, 0 failed.');
	assert.deepEqual(executed, [{ index: 1, name: '', status: 'ok', duration_ms: null }]);
});

test(
	'GitHub reads a reason of several lines on one',
	{ skip: process.platform === 'win32' },
	() => {
		const { stdout } = spawnSync(process.execPath, [COMMAND, '--input', '/no/a\rb\nc%'], {
			encoding: 'utf8',
			env: { ...process.env, GITHUB_ACTIONS: 'true' }
		});
		assert.ok(stdout.startsWith('::error::') && stdout.includes('/no/a%0Db%0Ac%25'), stdout);
		assert.equal(stdout.trimEnd().split(/[\r\n]/).length, 1);
	}
);
