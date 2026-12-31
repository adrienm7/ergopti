// tools/test/mutation/tools/test_runners/go_runners.test.js

/**
 * ==============================================================================
 * MODULE: The Runners Of The Go Tests
 * DESCRIPTION:
 * What each gate asks of Go, that every test it requires exists in the Go sources,
 * and that no other end than all of them passing is green.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const GO = repoPaths.abs('ergoptia.shared', 'core/network/native/go');
const OFFLINE = { GOTOOLCHAIN: 'local', GOPROXY: 'off', GOFLAGS: '-mod=readonly' };
const GATES = {
	'run-go-route-plan.cjs': {
		module: path.join(GO, 'route_plan'),
		folders: ['.'],
		args: ['test', '-count=1', '-v', './...'],
		env: OFFLINE,
		name: 'Go route plan twin',
		green: (count) => `[OK] Go route plan twin: ${count} tests answered the shared vectors.`
	},
	'run-go-proxy-relay.cjs': {
		module: path.join(GO, 'native_http'),
		folders: ['proxyrelay', 'cmd/ergopti-proxy-relay'],
		args: ['test', '-count=1', '-v', '-race', './proxyrelay/', './cmd/ergopti-proxy-relay/'],
		env: { ...OFFLINE, CGO_ENABLED: '1' },
		name: 'Go proxy relay',
		green: (count) => `[OK] Go proxy relay: ${count} required tests passed.`
	}
};

/** Runs a gate as a command over a Go that ends as told. */
function gate(script, result, { main = true } = {}) {
	const calls = [];
	const errors = [];
	const process_ = fakeProcess({ env: { KEPT: '1' } });
	process_.stderr = { write: (text) => errors.push(text) };
	const console_ = fakeConsole();
	const { exports } = load(tool('test', script), {
		main,
		process: process_,
		console: console_,
		fakes: { child_process: { spawnSync: (...given) => (calls.push(given), result) } }
	});
	return { ...exports, calls, code: process_.exitCode, transcript: errors, console: console_ };
}

for (const [script, wanted] of Object.entries(GATES)) {
	const { REQUIRED_TESTS: required } = gate(script, null, { main: false });
	const passes = required.map((name) => `--- PASS: ${name} (0.01s)\n`);
	const all = passes.join('');

	test(`${script}: each test it requires is one of the Go sources`, () => {
		const written = wanted.folders.flatMap((folder) =>
			fs
				.readdirSync(path.join(wanted.module, folder))
				.filter((name) => name.endsWith('_test.go'))
				.map((name) => fs.readFileSync(path.join(wanted.module, folder, name), 'utf8'))
		);
		assert.ok(required.length > 3 && new Set(required).size === required.length);
		for (const name of required)
			assert.ok(
				written.some((text) => text.includes(`func ${name}(t *testing.T)`)),
				name
			);
	});

	test(`${script}: the packages are tested again, offline and with the Go there is`, () => {
		const {
			calls,
			code,
			transcript,
			console: said
		} = gate(script, { status: 0, stdout: all, stderr: '' });
		assert.deepEqual(calls, [
			[
				'go',
				wanted.args,
				{ cwd: wanted.module, encoding: 'utf8', env: { KEPT: '1', ...wanted.env } }
			]
		]);
		assert.deepEqual([code, transcript], [0, []]);
		assert.deepEqual(said.lines, [['log', wanted.green(required.length)]]);
	});

	test(`${script}: a pass is read from both streams`, () => {
		const split = { status: 0, stdout: passes[0], stderr: passes.slice(1).join('') };
		assert.equal(gate(script, split).code, 0);
		assert.equal(gate(script, { status: 0, stdout: null, stderr: all }).code, 0);
		assert.equal(gate(script, { status: 0, stdout: all, stderr: null }).code, 0);
	});

	test(`${script}: a Go that is missing or fails is red, with what it said`, () => {
		const absent = gate(script, { error: { code: 'ENOENT' }, status: 0, stdout: all });
		assert.equal(absent.code, 1);
		assert.deepEqual(absent.console.lines, [
			['error', `[FAIL] ${wanted.name}: the Go toolchain could not run (ENOENT).`]
		]);
		const failed = gate(script, { status: 2, stdout: all, stderr: 'why' });
		assert.deepEqual([failed.code, failed.transcript], [1, [`${all}why`]]);
		assert.deepEqual(failed.console.lines, [
			['error', `[FAIL] ${wanted.name}: go test exited with 2.`]
		]);
		const mute = gate(script, { status: 1, stdout: null, stderr: null });
		assert.deepEqual([mute.code, mute.transcript], [1, ['']]);
	});

	test(`${script}: a required test that was skipped, renamed or not run is red`, () => {
		const [first, second] = required;
		const other = passes.slice(2).join('');
		for (const said of [
			'',
			`--- SKIP: ${first} (0.00s)\n--- PASS: ${second}Too (0.00s)\n`,
			`--- PASS: ${first}/deep (0.00s)\n--- FAIL: ${second} (0.00s)\n`
		]) {
			const {
				code,
				transcript,
				console: told
			} = gate(script, { status: 0, stdout: said + other, stderr: '' });
			assert.deepEqual([code, transcript], [1, [said + other]]);
			assert.deepEqual(told.lines, [
				['error', `[FAIL] ${wanted.name}: no passing run of ${first}, ${second}.`]
			]);
		}
	});

	test(`${script}: a module that is only read runs nothing`, () => {
		const { calls, code } = gate(script, null, { main: false });
		assert.deepEqual([calls, code], [[], undefined]);
	});
}
