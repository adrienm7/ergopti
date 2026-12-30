// tools/test/mutation/tools/test_runners/small_runners.test.js

/**
 * ==============================================================================
 * MODULE: The Runners Of One Suite
 * DESCRIPTION:
 * The commands that start one suite of another language: what they start, and that
 * a child that failed, was killed, could not start or ran nothing is never green.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { Exit, REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const ENDS = [
	[{ status: 1 }, 'exit status 1'],
	[{ status: null, signal: 'SIGKILL' }, 'exit status null'],
	[{ error: new Error('no such program'), status: null }, 'no such program']
];

/** Runs a script as a command whose children answer in turn, the last one for ever. */
function command(
	script,
	{ answers = [{ status: 0 }], env = {}, platform = 'linux', fakes = {} } = {}
) {
	const calls = [];
	const spawnSync = (program, args, options) => {
		calls.push({ program, args, options });
		const answer = answers[Math.min(calls.length, answers.length) - 1];
		return typeof answer === 'function' ? answer(args) : answer;
	};
	const process_ = fakeProcess({ env, platform });
	const console_ = fakeConsole();
	let code;
	try {
		load(script, {
			main: true,
			process: process_,
			console: console_,
			fakes: { child_process: { spawnSync }, ...fakes }
		});
		code = process_.exitCode ?? 0;
	} catch (error) {
		if (!(error instanceof Exit)) throw error;
		code = error.code;
	}
	return { calls, code, out: console_.out, err: console_.err };
}

const XKB = tool('test', 'run-xkb-python-tests.cjs');
const XKB_SUITES = ['generation', 'installation'].map((name) =>
	repoPaths.rel(`ergopti.linux.xkb_${name}`, 'tests', 'run_all_tests.py')
);

test('both XKB suites run, from the root and with one encoding', () => {
	const { calls, code, out } = command(XKB, { env: { A: '1' } });
	assert.equal(code, 0);
	assert.deepEqual(
		calls,
		XKB_SUITES.map((suite) => ({
			program: 'python',
			args: [suite],
			options: { cwd: REPO, stdio: 'inherit', env: { A: '1', PYTHONIOENCODING: 'utf-8' } }
		}))
	);
	assert.deepEqual(out, [
		...XKB_SUITES.map((suite) => `\n=== python ${suite} ===`),
		'\nAll 2 XKB Python suites passed.'
	]);
	assert.equal(command(XKB, { env: { PYTHON: 'py3' } }).calls[0].program, 'py3');
});

for (const [ended, said] of ENDS)
	test(`an XKB suite that ends with ${said} fails the run, which goes on`, () => {
		const { calls, code, err, out } = command(XKB, { answers: [ended, { status: 0 }] });
		assert.deepEqual([calls.length, code], [2, 1]);
		assert.deepEqual(err, [
			`FAILED ${XKB_SUITES[0]}: ${said}`,
			'\n1/2 XKB Python suite(s) failed.'
		]);
		assert.ok(!out.some((line) => line.includes('passed')));
	});

const NETWORK = tool('test', 'run-python-network-tests.cjs');
const NETWORK_FILES = [
	'test_managed_http.py',
	'test_native_http.py',
	'test_native_http_bounds.py',
	'test_native_ollama_api.py',
	'test_python_network_proxy_policy.py',
	'test_python_proxy_auth_relay.py'
];
const ran = (count) => ({
	status: 0,
	stderr: `.\nRan ${count} test${count === 1 ? '' : 's'} in 1s\n\nOK\n`
});

/** Runs the network suites; httpx2 answers the first question. */
function network({ httpx2 = 0, answers = [ran(2)], found = NETWORK_FILES, ...more } = {}) {
	let files = 0;
	const answer = (args) =>
		args[0] === '-c' ? { status: httpx2 } : answers[Math.min(++files, answers.length) - 1];
	return command(NETWORK, {
		answers: [answer],
		fakes: {
			fs: { readdirSync: () => [...found, 'helper.py', 'test_notes.txt', 'my_test_x.py'] },
			'../lib/host/python.cjs': { pythonExecutable: () => 'the-python' }
		},
		...more
	});
}

test('every network file runs and its tests are counted', () => {
	const { calls, code, out } = network({ env: { A: '1' }, answers: [ran(1), ran(2)] });
	assert.equal(code, 0);
	const [asked, ...files] = calls;
	assert.deepEqual([asked.program, asked.args], ['the-python', ['-c', 'import httpx2']]);
	assert.deepEqual(
		files.map(({ args }) => args),
		NETWORK_FILES.map((name) => [path.join(REPO, tool('test', 'python-network', name))])
	);
	assert.deepEqual(files[0].options, {
		encoding: 'utf8',
		env: { A: '1', PYTHONIOENCODING: 'utf-8', PYTHONDONTWRITEBYTECODE: '1' }
	});
	assert.deepEqual(out.slice(0, 2), [
		'OK test_managed_http.py: 1 tests',
		'OK test_native_http.py: 2 tests'
	]);
	assert.equal(out.at(-1), '\n11 Python network tests passed.');
});

test('a file whose need is missing is said to be skipped, with the reason', () => {
	const without = network({ httpx2: 1 });
	assert.equal(without.code, 0);
	assert.equal(without.out[0], 'SKIP test_managed_http.py: the-python has no httpx2 package');
	assert.equal(without.out.at(-1), '\n10 Python network tests passed.');
	const windows = network({ platform: 'win32' });
	assert.deepEqual(
		windows.out.slice(0, 4),
		NETWORK_FILES.slice(0, 4).map(
			(name) => `SKIP ${name}: its scripted worker is a POSIX shell script`
		)
	);
	assert.equal(windows.out.at(-1), '\n4 Python network tests passed.');
});

test('a file nothing lists fails the run', () => {
	const { code, err } = network({ found: [...NETWORK_FILES, 'test_new.py'] });
	assert.equal(code, 1);
	assert.deepEqual(err, ['\ntest_new.py is not listed in run-python-network-tests.cjs']);
});

for (const [ended, said] of [
	...ENDS.map(([answer, words]) => [answer, `${words}, 0 test(s) run\n`]),
	[ran(0), `exit status 0, 0 test(s) run\n${ran(0).stderr}`],
	[{ status: 0 }, 'exit status 0, 0 test(s) run\n'],
	[{ ...ran(3), status: 1 }, `exit status 1, 3 test(s) run\n${ran(3).stderr}`]
])
	test(`a network file that ends with ${JSON.stringify(said)} fails the run`, () => {
		const { code, err } = network({ answers: [ran(1), ended, ran(1)] });
		assert.equal(code, 1);
		assert.deepEqual(err, [`\ntest_native_http.py: ${said}`]);
	});

/** Loads a runner that takes its ports, and calls it. */
function called(script, result, ports = {}) {
	const { run } = load(tool('test', script), { fakes: { child_process: {} } }).exports;
	const calls = [];
	const said = { log: [], error: [] };
	const code = run({
		spawn: (...call) => {
			calls.push(call);
			return Array.isArray(result) ? result[calls.length - 1] : result;
		},
		log: (line) => said.log.push(line),
		error: (line) => said.error.push(line),
		...ports
	});
	return { code, calls, ...said };
}

test('the X11 qualification runs on Linux, and elsewhere says that it did not', () => {
	const linux = called('run-linux-xkb-source.cjs', { status: 0 }, { platform: 'linux' });
	assert.equal(linux.code, 0);
	const [[program, args, options]] = linux.calls;
	assert.deepEqual(
		[program, args],
		['luajit', ['tests/hardware/layouts/run_xkb_source_qualification.lua']]
	);
	assert.deepEqual(
		[options.cwd, options.stdio, options.timeout, options.env.LUA_PATH],
		[
			repoPaths.abs('ergoptia.linux'),
			'inherit',
			180000,
			'./?.lua;./?/init.lua;../common/?.lua;../common/?/init.lua;;'
		]
	);
	assert.deepEqual(linux.log, ['[OK] Actual X11 group/keymap source qualification passed.']);
	const other = called('run-linux-xkb-source.cjs', { status: 9 }, { platform: 'win32' });
	assert.deepEqual([other.code, other.calls], [0, []]);
	assert.match(other.log[0], /^\[DEFERRED\] Native X11 source qualification requires Linux/);
});

for (const [script, platform, starts] of [
	['run-linux-xkb-source.cjs', 'linux', 1],
	['run-macos-swift-launcher.cjs', 'darwin', 3]
])
	test(`${script} is red for each child that did not end well`, () => {
		for (let at = 0; at < starts; at++) {
			const with_ = (answer) =>
				called(
					script,
					Array.from({ length: starts }, (_, index) => (index === at ? answer : { status: 0 })),
					{ platform }
				);
			assert.equal(with_({ status: 5 }).code, 5);
			assert.equal(with_({ status: null }).code, 1);
			const absent = with_({ error: new Error('ENOENT'), status: 0 });
			assert.equal(absent.code, 1);
			assert.equal(absent.calls.length, at + 1, 'nothing runs after it');
			assert.match(absent.error[0], /^\[FAIL\] .*: ENOENT$/);
			assert.ok(!absent.log.some((line) => line.startsWith('[OK]')));
		}
	});

test('each of these commands ends with the status of its child', () => {
	for (const [name, platform] of [
		['run-linux-xkb-source.cjs', 'linux'],
		['run-macos-swift-launcher.cjs', 'darwin']
	])
		assert.equal(command(tool('test', name), { platform, answers: [{ status: 6 }] }).code, 6, name);
});

test('these commands run nothing when they are only read', () => {
	for (const name of ['run-linux-xkb-source.cjs', 'run-macos-swift-launcher.cjs']) {
		const read = load(tool('test', name), { fakes: { fs: {}, child_process: {} } });
		assert.equal(read.process.exitCode, undefined, name);
	}
});

test('the Swift launcher is linted, built as released, then tested', () => {
	const launcher = repoPaths.abs('ergoptia.macos', 'launcher');
	const PLIST = fs.readdirSync(launcher).find((name) => name.endsWith('.remap-guardian.plist'));
	const manifest = fs.readFileSync(path.join(launcher, 'Package.swift'), 'utf8');
	const APP = /\.executable\(\s*name: "(\w+)"/.exec(manifest)[1];
	const { code, calls, log } = called(
		'run-macos-swift-launcher.cjs',
		{ status: 0 },
		{ platform: 'darwin' }
	);
	assert.equal(code, 0);
	assert.deepEqual(
		calls.map(([program, args]) => [program, ...args]),
		[
			['plutil', '-lint', path.join(launcher, PLIST)],
			['swift', 'build', '-c', 'release', '--product', APP, '--package-path', launcher],
			['swift', 'test', '--package-path', launcher]
		]
	);
	assert.ok(fs.existsSync(calls[0][1][1]), 'the file to lint is where it is looked for');
	assert.ok(calls.every(([, , options]) => options.cwd === REPO && options.stdio === 'inherit'));
	assert.deepEqual(log, [
		'[OK] macOS Swift launcher release build, plist lint, and XCTest passed.'
	]);
	const linux = called('run-macos-swift-launcher.cjs', { status: 3 }, { platform: 'linux' });
	assert.deepEqual([linux.code, linux.calls], [0, []]);
	assert.match(linux.log[0], /^\[DEFERRED\] Swift launcher compilation requires macOS/);
});

const NATIVE = ['ergoptia.windows', 'platform/native'];
const PORTABLE = {
	'run-windows-hook-trace-core.cjs': {
		sources: ['hook_trace.c', 'hook_trace_test.c'],
		folder: 'ergopti-hook-trace-',
		binary: 'route-test',
		said: [
			'Portable hook-trace execution target: linux/x64.',
			'Native callback collection and Windows qualification remain UNRUN.'
		],
		name: 'hook-trace core'
	},
	'run-windows-replay-route-core.cjs': {
		sources: ['replay_route_core.c', 'replay_route_core_test.c'],
		folder: 'ergopti-replay-route-',
		binary: 'route-test',
		said: [
			'Portable replay-route execution target: linux/x64.',
			'Production hook/FIFO registration adapters are not activated by this runner.'
		],
		name: 'replay-route core'
	},
	'run-windows-terminal-output-plan.cjs': {
		sources: ['replay_route_core.c', 'terminal_output_plan.c', 'terminal_output_plan_test.c'],
		folder: 'ergopti-output-plan-',
		binary: 'output-test',
		said: [
			'Portable terminal-output-plan execution target: linux/x64.',
			'No OS dispatch, production activation or Windows native qualification occurs.'
		],
		name: 'terminal-output plan'
	}
};
for (const [script, wanted] of Object.entries(PORTABLE)) {
	const built = (args, answer, { platform = 'linux', compile = () => {}, main = true } = {}) => {
		const made = [];
		const calls = [];
		const removed = [];
		const process_ = fakeProcess({ argv: ['node', script, ...args], platform, arch: 'x64' });
		const console_ = fakeConsole();
		load(tool('test', script), {
			main,
			process: process_,
			console: console_,
			fakes: {
				fs: {
					mkdtempSync: (prefix) => `${prefix}X`,
					rmSync: (...given) => removed.push(given)
				},
				child_process: { spawnSync: (...call) => (calls.push(call), answer) },
				'./lib/portable-c-compiler.cjs': {
					compilePortable(options) {
						made.push(options);
						compile();
					}
				},
				'./lib/hang-bound.cjs': { HANG_BOUND_MS: 77 }
			}
		});
		return {
			made,
			calls,
			removed,
			code: process_.exitCode ?? 0,
			out: console_.out,
			err: console_.err
		};
	};
	const folder = path.join(os.tmpdir(), `${wanted.folder}X`);

	test(`${script} compiles its sources and runs what they made`, () => {
		const { made, calls, removed, code, out } = built([], { status: 0, signal: null });
		const binary = path.join(folder, wanted.binary);
		assert.deepEqual(made, [
			{
				sources: wanted.sources.map((name) => repoPaths.abs(...NATIVE, name)),
				binary,
				sanitize: false,
				cwd: REPO
			}
		]);
		assert.ok(made[0].sources.every((file) => fs.existsSync(file)));
		assert.deepEqual(calls, [[binary, [], { cwd: REPO, stdio: 'inherit', timeout: 77 }]]);
		assert.deepEqual([code, out], [0, wanted.said]);
		assert.deepEqual(removed, [[folder, { recursive: true, force: true }]]);
		const sanitized = built(['--sanitize'], { status: 0, signal: null }, { platform: 'win32' });
		assert.equal(sanitized.made[0].sanitize, true);
		assert.equal(sanitized.made[0].binary, `${binary}.exe`);
	});

	test(`${script} runs nothing when it is only read`, () => {
		const { made, calls } = built([], { status: 0, signal: null }, { main: false });
		assert.deepEqual([made, calls], [[], []]);
	});

	test(`${script} is red whatever went wrong, and leaves no folder`, () => {
		for (const [answer, words] of [
			[{ status: 3, signal: null }, `exited with 3.`],
			[{ status: null, signal: 'SIGABRT' }, 'terminated by SIGABRT.'],
			[{ error: new Error('timed out'), status: null, signal: null }, 'timed out']
		]) {
			const { code, err, out, removed } = built([], answer);
			assert.deepEqual([code, out.length, removed.length], [1, 0, 1]);
			assert.ok(
				err[0].startsWith(`FAIL portable ${wanted.name}: `) && err[0].includes(words),
				err[0]
			);
		}
		const failed = built(
			[],
			{ status: 0 },
			{
				compile() {
					throw new Error('does not compile');
				}
			}
		);
		assert.deepEqual([failed.code, failed.calls, failed.removed.length], [1, [], 1]);
		for (const args of [['--other'], ['--sanitize', '--sanitize']]) {
			const refused = built(args, { status: 0, signal: null });
			assert.deepEqual([refused.code, refused.made], [1, []]);
		}
	});
}
