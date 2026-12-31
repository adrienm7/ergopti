// tools/test/mutation/tools/test_runners/hs274_runner.test.js

/**
 * ==============================================================================
 * MODULE: The Aggregate Of The HS-274 Checks
 * DESCRIPTION:
 * Which suites and C++ tests it starts and how, what it keeps of each failure for
 * the last line of its output, and that it never stops at the first one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const DIAGNOSTICS = tool('diagnostics');
const EXCLUDED = ['hs274_helper_environment_test.py', 'hs274_shutdown_test.py'];
const SOURCES = ['hs274-raw-capture-test', 'hs274-stream-session-test'];
const RAN = { status: 0, signal: null, stdout: '', stderr: 'Ran 1 test in 0.1s\n\nOK\n' };
const RECEIPT = 'HS274_FAILURE_RECEIPT ';

/** Runs the aggregate over some suites whose programs end as told. */
function aggregate({
	names = ['hs274_a_test.py'],
	ends = () => RAN,
	env = {},
	platform = 'linux',
	excluded = EXCLUDED
} = {}) {
	const calls = [];
	const removed = [];
	const made = [];
	const streams = { stdout: [], stderr: [] };
	const process_ = fakeProcess({ env: { KEPT: '1', ...env }, platform });
	for (const name of Object.keys(streams))
		process_[name] = { write: (text) => streams[name].push(text) };
	const console_ = fakeConsole();
	load(tool('test', 'run-hs274-diagnostics-tests.cjs'), {
		process: process_,
		console: console_,
		fakes: {
			fs: {
				readdirSync: (folder) => (
					assert.equal(folder, path.join(REPO, DIAGNOSTICS)),
					['notes_test.py', 'hs274_x.py', 'xhs274_y_test.py', ...names, ...excluded]
				),
				mkdtempSync: (prefix) => (made.push(prefix), '/build'),
				rmSync: (...given) => removed.push(given)
			},
			child_process: {
				spawnSync(command, args, options) {
					calls.push({ command, args, options });
					const answer = ends(command, args);
					if (answer instanceof Error) throw answer;
					return answer;
				}
			}
		}
	});
	const { err } = console_;
	const line = err.find((text) => text.startsWith(RECEIPT));
	return {
		calls,
		removed,
		made,
		streams,
		code: process_.exitCode,
		out: console_.out,
		err,
		receipt: line && JSON.parse(line.slice(RECEIPT.length))
	};
}
const suitesOf = ({ calls }) =>
	calls.filter(({ args }) => args[0] === '-m').map(({ args }) => args.at(-1));

test('each suite then each C++ test runs, from the root', () => {
	const { calls, removed, made, code, out } = aggregate({
		names: ['hs274_b_test.py', 'hs274_a_test.py']
	});
	assert.equal(code, undefined);
	const options = {
		cwd: REPO,
		stdio: ['inherit', 'pipe', 'pipe'],
		encoding: 'utf8',
		maxBuffer: 1048576,
		env: { KEPT: '1', PYTHONIOENCODING: 'utf-8' }
	};
	const python = (suite) => ({
		command: 'python3',
		args: ['-m', 'unittest', 'discover', '-s', DIAGNOSTICS, '-p', suite],
		options
	});
	const flags = ['-std=c++17', '-Wall', '-Wextra', '-Werror', '-pthread'];
	const built = SOURCES.flatMap((name) => [
		{
			command: 'c++',
			args: [...flags, path.join(DIAGNOSTICS, `${name}.cpp`), '-o', path.join('/build', name)],
			options
		},
		{ command: path.join('/build', name), args: [], options }
	]);
	assert.deepEqual(calls, [python('hs274_a_test.py'), python('hs274_b_test.py'), ...built]);
	assert.ok(SOURCES.every((name) => fs.existsSync(path.join(REPO, DIAGNOSTICS, `${name}.cpp`))));
	assert.deepEqual(out, [
		...['a', 'b'].map((name) => `\n=== python3 -m unittest hs274_${name}_test.py ===`),
		...SOURCES.flatMap((name) => [`\n=== c++ ${name}.cpp ===`, `\n=== ${name} ===`]),
		'\nAll 2 HS-274 Python suites and 2 C++ tests passed.'
	]);
	assert.deepEqual(
		[made, removed],
		[[path.join(os.tmpdir(), 'ergopti-hs274-cpp-')], [['/build', { recursive: true, force: true }]]]
	);
});

test('the programs are those of the environment, or of the system', () => {
	const commands = (options) =>
		[...new Set(aggregate(options).calls.map(({ command }) => command))].slice(0, 2);
	assert.deepEqual(commands({ env: { PYTHON: 'py', CXX: 'g++' } }), ['py', 'g++']);
	assert.deepEqual(commands({ platform: 'win32' }), ['python', 'c++']);
});

test('what a child says is passed on, and nothing for one that is silent', () => {
	const { streams } = aggregate({
		ends: (command) => (command === 'c++' ? { ...RAN, stdout: 'built', stderr: null } : RAN)
	});
	assert.deepEqual(streams.stdout, ['built', 'built']);
	assert.deepEqual(streams.stderr, Array(3).fill(RAN.stderr));
});

for (const [what, answer, kept] of [
	[
		'fails',
		{ ...RAN, status: 7, stdout: 'o' },
		{ exit_code: 7, stdout: { head: 'o', tail: '', omitted_bytes: 0 } }
	],
	[
		'is killed',
		{ ...RAN, status: null, signal: 'SIGTERM' },
		{ exit_code: null, signal: 'SIGTERM' }
	],
	[
		'is killed though it says 0',
		{ ...RAN, signal: 'SIGTERM' },
		{ exit_code: 0, signal: 'SIGTERM' }
	],
	[
		'cannot start',
		{ ...RAN, error: Object.assign(new Error('no'), { code: 'ENOENT' }) },
		{ error_code: 'ENOENT', error: { head: 'no', tail: '', omitted_bytes: 0 } }
	],
	[
		'throws',
		new Error('spawn'),
		{ exit_code: null, error: { head: 'spawn', tail: '', omitted_bytes: 0 } }
	]
])
	test(`a suite that ${what} is kept for the end, and the others still run`, () => {
		const world = aggregate({
			names: ['hs274_a_test.py', 'hs274_b_test.py'],
			ends: (command, args) => (args.at(-1) === 'hs274_a_test.py' ? answer : RAN)
		});
		assert.deepEqual(
			[world.code, suitesOf(world), world.calls.length],
			[1, ['hs274_a_test.py', 'hs274_b_test.py'], 6]
		);
		const label = 'python3 -m unittest hs274_a_test.py';
		const { failures, ...receipt } = world.receipt;
		assert.deepEqual(receipt, {
			schema: 1,
			capture_limit_bytes: 1048576,
			excerpt_limit_bytes: 4096
		});
		assert.equal(failures.length, 1);
		const none = { head: '', tail: '', omitted_bytes: 0 };
		const stderr = answer.stderr ? { ...none, head: answer.stderr } : none;
		assert.deepEqual(failures[0], {
			kind: 'child',
			label,
			exit_code: 0,
			signal: null,
			error_code: null,
			error: none,
			stdout: none,
			stderr,
			...kept
		});
		assert.deepEqual(world.err.slice(0, 2), [
			'\n1 HS-274 diagnostics check(s) failed:',
			`  - ${label}`
		]);
		assert.ok(world.err.at(-1).startsWith(RECEIPT));
		assert.ok(!world.out.some((line) => line.includes('passed')));
	});

test('a source that does not compile has no test to run', () => {
	const { calls, code } = aggregate({
		ends: (command) => (command === 'c++' ? { ...RAN, status: 1 } : RAN)
	});
	assert.deepEqual(
		[code, calls.filter(({ command }) => command.startsWith('/build')).length],
		[1, 0]
	);
});

test('a C++ test has no count of tests to give', () => {
	assert.equal(
		aggregate({ ends: (command) => (command === 'python3' ? RAN : { ...RAN, stderr: '' }) }).code,
		undefined
	);
});

test('an exclusion that names nothing, or no suite at all, is a failure', () => {
	const stale = aggregate({ excluded: [EXCLUDED[0]] });
	assert.deepEqual(
		[stale.code, stale.receipt.failures],
		[1, [{ kind: 'inventory', label: `stale exclusion ${EXCLUDED[1]}: the file no longer exists` }]]
	);
	const none = aggregate({ names: [] });
	assert.deepEqual(
		[none.code, none.receipt.failures],
		[1, [{ kind: 'inventory', label: `no hs274_*_test.py suite found in ${tool('diagnostics')}` }]]
	);
});

test('a long failure keeps its two ends, cut between characters', () => {
	const kept = (stdout) =>
		aggregate({ ends: (command, args) => (args[0] === '-m' ? { ...RAN, status: 1, stdout } : RAN) })
			.receipt.failures[0].stdout;
	assert.deepEqual(kept('a'.repeat(4096)), { head: 'a'.repeat(4096), tail: '', omitted_bytes: 0 });
	assert.deepEqual(kept(`${'a'.repeat(2048)}b${'c'.repeat(2048)}`), {
		head: 'a'.repeat(2048),
		tail: 'c'.repeat(2048),
		omitted_bytes: 1
	});
	for (const letter of ['é', '€', 'ー', '🙂']) {
		const size = Buffer.byteLength(letter);
		for (let shift = 0; shift < size; shift++) {
			const text = `${'x'.repeat(shift)}${letter.repeat(3000)}`;
			const { head, tail, omitted_bytes: omitted } = kept(text);
			assert.ok(text.startsWith(head) && text.endsWith(tail));
			assert.equal(
				Buffer.byteLength(head) + omitted + Buffer.byteLength(tail),
				Buffer.byteLength(text)
			);
			assert.ok(Buffer.byteLength(head) > 2048 - size && Buffer.byteLength(head) <= 2048);
			assert.ok(Buffer.byteLength(tail) > 2048 - size && Buffer.byteLength(tail) <= 2048);
		}
	}
});
