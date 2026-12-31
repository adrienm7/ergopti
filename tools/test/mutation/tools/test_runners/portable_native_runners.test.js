// tools/test/mutation/tools/test_runners/portable_native_runners.test.js

/**
 * ==============================================================================
 * MODULE: The Portable Runners Of The Native Checks
 * DESCRIPTION:
 * The navigation cases compiled on Linux and the controls of the macOS observers:
 * what is started, how many must answer, and that fewer is never green.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const NAV = tool('test', 'run-nav-event-owner-portable.cjs');
const NATIVE = repoPaths.abs('ergoptia.windows', 'platform/native');
const SUPPORT = path.join(REPO, tool('test', 'support', 'nav_event_owner_portable'));
const EDITOR = 'native editor receiver matrix';
const names = (count) => [...Array.from({ length: count - 1 }, (_, at) => `case ${at}`), EDITOR];
const table = (cases) =>
	`NavTestCase tests[] = {\n${cases.map((name, at) => `\t\t{ "${name}", test_${at} },`).join('\n')}\n\t};`;

/** Runs the navigation cases with a compiler and programs that end as told. */
function navigation({
	args = [],
	source = table(names(34)),
	ends = () => ({ status: 0, signal: null }),
	platform = 'linux',
	arch = 'x64',
	env = {},
	main = true
} = {}) {
	const calls = [];
	const removed = [];
	const process_ = fakeProcess({ argv: ['node', NAV, ...args], platform, arch, env });
	const console_ = fakeConsole();
	const { exports } = load(NAV, {
		main,
		process: process_,
		console: console_,
		fakes: {
			fs: {
				readFileSync: (file) => (
					assert.equal(file, path.join(NATIVE, 'nav_event_owner_test.c')),
					source
				),
				mkdtempSync: (prefix) => (
					assert.equal(prefix, path.join(os.tmpdir(), 'ergopti-nav-portable-')),
					'/build'
				),
				rmSync: (...given) => removed.push(given)
			},
			child_process: { spawnSync: (...call) => (calls.push(call), ends(...call)) },
			'./lib/hang-bound.cjs': { HANG_BOUND_MS: 55 }
		}
	});
	return {
		...exports,
		calls,
		removed,
		code: process_.exitCode,
		out: console_.out,
		err: console_.err
	};
}

test('the navigation core is compiled with its support, then each case runs alone', () => {
	const { calls, removed, code, out } = navigation();
	const flags = [
		'-std=c11',
		'-Wall',
		'-Wextra',
		'-Werror',
		'-D_POSIX_C_SOURCE=200809L',
		'-D_WIN32=1',
		'-DERGOPTI_NAV_TESTING=1',
		'-pthread',
		'-I',
		SUPPORT,
		'-I',
		NATIVE
	];
	const support = (name) => path.join(SUPPORT, name);
	const native = [
		'nav_event_owner.c',
		'replay_route_core.c',
		'terminal_output_plan.c',
		'hook_trace.c',
		'nav_event_owner_test.c'
	].map((name) => path.join(NATIVE, name));
	const options = { cwd: REPO, stdio: 'inherit', timeout: 55 };
	const runtime = path.join('/build', 'runtime_test');
	const binary = path.join('/build', 'nav_event_owner_test');
	assert.deepEqual(calls, [
		['cc', ['--version'], options],
		['cc', [...flags, support('runtime_test.c'), support('runtime.c'), '-o', runtime], options],
		[runtime, [], options],
		['cc', [...flags, ...native, support('runtime.c'), '-o', binary], options],
		...names(34)
			.slice(0, -1)
			.map((name) => [binary, [name], options])
	]);
	for (const file of [...native, support('runtime_test.c'), support('runtime.c')])
		assert.ok(fs.existsSync(file), file);
	assert.deepEqual([code, removed], [undefined, [['/build', { recursive: true, force: true }]]]);
	assert.deepEqual(out, [
		'Portable production C cases passed: 33/33.',
		'Windows native qualification: unavailable on this target.',
		`Windows-only case not executed: ${EDITOR}.`
	]);
	assert.equal(navigation({ env: { CC: 'clang' } }).calls[0][0], 'clang');
	assert.deepEqual(navigation({ main: false }).calls, []);
});

test('one case may be asked for by its exact name', () => {
	const { calls, out } = navigation({ args: ['case 3'] });
	assert.deepEqual(
		calls.slice(4).map(([, args]) => args),
		[['case 3']]
	);
	assert.equal(out[0], 'Portable production C cases passed: 1/1.');
});

test('a navigation run that proves less than it says is refused', () => {
	const refused = (options) => {
		const { code, err, out } = navigation(options);
		assert.deepEqual([code, out], [1, []]);
		return err[0].replace('FAIL portable navigation: ', '');
	};
	assert.match(refused({ platform: 'darwin' }), /^This runner requires an actual Linux host\./);
	assert.match(refused({ arch: 'arm64' }), /^The production navigation ABI requires x64\./);
	assert.match(refused({ args: ['a', 'b'] }), /^Expected at most one exact test name\./);
	assert.match(refused({ args: ['other'] }), /^Unknown native test name: other/);
	assert.match(refused({ args: [EDITOR] }), /^The native editor matrix requires Windows\./);
	assert.match(
		refused({ source: 'int main;' }),
		/^Native navigation test registration table is missing\./
	);
	assert.match(
		refused({ source: table(names(33)) }),
		/^Native registration floor must not shrink silently\./
	);
	assert.match(
		refused({ source: table([...names(34), 'case 1']) }),
		/^Native test names must be unique\./
	);
	assert.match(
		refused({ source: table(names(35).slice(0, -1)) }),
		/^Native-only editor registration must occur exactly once\./
	);
	assert.match(
		refused({ source: table(names(34)).replace('test_3', '&test_3') }),
		/^Every native registration must be parsed/
	);
});

test('a navigation case that fails, hangs or dies ends the run without its folder', () => {
	for (const [end, said] of [
		[{ status: 2, signal: null }, 'exited with 2.'],
		[{ status: null, signal: 'SIGABRT' }, 'terminated by SIGABRT.'],
		[{ status: 0, signal: null, error: new Error('ETIMEDOUT') }, 'ETIMEDOUT']
	]) {
		const { code, err, removed, calls } = navigation({
			ends: (_, args) => (args[0] === 'case 1' ? end : { status: 0, signal: null })
		});
		assert.deepEqual([code, removed.length, calls.length], [1, 1, 6]);
		assert.ok(err[0].includes(said), err[0]);
	}
});

const CANVAS = tool('test', 'run-macos-tooltip-canvas-tests.cjs');
const CONTROLS = {
	'macos_tooltip_canvas_test.py': 54,
	'macos_webview_binding_test.py': 34,
	'macos_action_picker_pool_test.py': 19,
	'macos_layout_manager_pool_test.py': 22,
	'macos_permission_dialog_pool_test.py': 23,
	'macos_metrics_apps_page_test.py': 24
};
const EXACT = Object.keys(CONTROLS).slice(3);
const ORDERS = ['layout_manager', 'permission_dialog'].flatMap((name) =>
	['forward', 'reverse'].map((order) => [`macos_${name}_pool_observer_test.lua`, order])
);
const unittest = (count) => ({
	status: 0,
	signal: null,
	stdout: '',
	stderr: `...\nRan ${count} tests in 1s\n\nOK\n`
});
const observed = (count = 14) => ({
	...{ status: 0, signal: null, stderr: '' },
	stdout: `${Array.from({ length: count }, (_, at) => `PASS_PURE_OBSERVER\tcontrol ${at}\n`).join('')}PURE_OBSERVER_ONLY\t${count}\n`
});

/** Runs the controls; `python` and `lua` change what one of them answers. */
function canvas({
	python = () => ({}),
	lua = () => ({}),
	env = {},
	runtime = () => 'luajit',
	paths = path
} = {}) {
	const calls = [];
	const said = { log: [], error: [] };
	const { run } = load(CANVAS, {
		fakes: {
			child_process: {},
			path: paths,
			'./run-linux-lua.cjs': { findRuntime: runtime }
		}
	}).exports;
	const code = run({
		env,
		log: (line) => said.log.push(line),
		error: (line) => said.error.push(line),
		spawn(...call) {
			calls.push(call);
			const [, args] = call;
			if (args[0] === '-m') {
				const pattern = args[args.indexOf('-p') + 1];
				return { ...unittest(CONTROLS[pattern]), ...python(pattern) };
			}
			return { ...observed(), ...lua(path.basename(args[0]), args[1]) };
		}
	});
	return { code, calls, ...said };
}

test('every control of the macOS observers runs, in both orders', () => {
	const env = { PYTHON: 'py' };
	const { code, calls, log, error } = canvas({ env });
	assert.deepEqual([code, error], [0, []]);
	const options = { cwd: REPO, env, encoding: 'utf8' };
	const diagnostics = path.join(REPO, tool('diagnostics'));
	assert.deepEqual(calls, [
		...Object.keys(CONTROLS).map((pattern) => [
			'py',
			['-m', 'unittest', 'discover', '-s', tool('diagnostics'), '-p', pattern, '-v'],
			options
		]),
		...ORDERS.map(([script, order]) => [
			'luajit',
			[path.join(diagnostics, script), order, path.dirname(repoPaths.abs('ergoptia.macos'))],
			options
		])
	]);
	for (const name of [...Object.keys(CONTROLS), ...ORDERS.map(([script]) => script)])
		assert.ok(fs.existsSync(path.join(diagnostics, name)), name);
	assert.deepEqual(log.slice(0, 2), [
		unittest(54).stderr,
		'macos_tooltip_canvas_test.py: 54 pure controls passed; native execution remains separate'
	]);
	assert.equal(log.length, 6 * 2 + 4);
	assert.equal(log.at(-1), observed().stdout);
	assert.equal(canvas().calls[0][0], 'python3');
	const windows = canvas({ paths: path.win32 }).calls.at(-1)[1][0];
	assert.ok(windows.endsWith(`/${tool('diagnostics', ORDERS.at(-1)[0])}`), windows);
	assert.ok(!windows.includes('\\'));
	const loud = canvas({ python: () => ({ stdout: 'out' }) });
	assert.deepEqual(loud.log.slice(0, 2), ['out', unittest(54).stderr]);
	const split = canvas({
		python: (pattern) => ({ stdout: unittest(CONTROLS[pattern]).stderr, stderr: '' })
	});
	assert.equal(split.code, 0, 'the count is read from either stream');
	assert.ok(![...loud.log, ...split.log, ...log].includes(''), 'nothing said is not told');
	const mum = canvas({ lua: () => ({ status: 1, stdout: '' }) });
	assert.ok(!mum.log.includes(''));
});

for (const [pattern, minimum] of Object.entries(CONTROLS))
	test(`${pattern} needs its ${minimum} controls, all passing`, () => {
		const isExact = EXACT.includes(pattern);
		const with_ = (answer) => canvas({ python: (name) => (name === pattern ? answer : {}) });
		const position = Object.keys(CONTROLS).indexOf(pattern) + 1;
		const refused = (answer, said) => {
			const { code, calls, error } = with_(answer);
			assert.deepEqual([code, calls.length, error], [1, position, [`${pattern} ${said}`]]);
		};
		const few = `did not complete all ${minimum} pure controls without skips`;
		refused({ ...unittest(minimum), status: 3 }, 'pure controls failed: exit 3');
		refused({ ...unittest(minimum), error: new Error('ENOENT') }, 'pure controls failed: ENOENT');
		refused(unittest(minimum - 1), few);
		refused({ stdout: '', stderr: '' }, few);
		refused({ stdout: null, stderr: null }, few);
		refused({ stderr: `Ran ${minimum} tests in 1s\n\nOK (skipped=1)\n` }, few);
		const more = with_(unittest(minimum + 1));
		assert.equal(more.code, isExact ? 1 : 0, 'one more control');
		const doubtful = [
			{ stdout: `Ran ${minimum} tests in 1s\n` },
			{ stdout: 'OK\n' },
			{ stdout: 'FAILED (errors=1)\n' },
			{ stdout: 'ERROR: x\n' },
			{ stdout: 'FAIL: x\n' },
			{ stdout: 'one was skipped\n' },
			{ stdout: undefined },
			{ stdout: unittest(minimum).stderr, stderr: undefined },
			{ signal: 'SIGTERM' }
		];
		for (const answer of doubtful)
			assert.equal(with_(answer).code, isExact ? 1 : 0, JSON.stringify(answer));
	});

test('an observer that says anything but its fourteen controls is red', () => {
	ORDERS.forEach(([script, order], index) => {
		const with_ = (answer) =>
			canvas({ lua: (name, asked) => (name === script && asked === order ? answer : {}) });
		const refused = (answer, said) => {
			const { code, calls, error } = with_(answer);
			assert.deepEqual(
				[code, calls.length, error],
				[1, 6 + index + 1, [`${script} ${order} ${said}`]]
			);
		};
		const died = 'observer process failed';
		for (const answer of [
			{ status: 1 },
			{ error: new Error('x') },
			{ signal: 'SIGKILL' },
			{ stdout: null },
			{ stderr: undefined },
			{ stderr: 'warning' }
		])
			refused(answer, died);
		const few = 'did not complete exactly 14 pure observer controls';
		const { stdout } = observed();
		for (const text of [
			observed(13).stdout,
			observed(15).stdout,
			stdout.replace('control 3', 'control 4'),
			stdout.replace('PASS_PURE_OBSERVER\tcontrol 0', 'PASS'),
			stdout.replace('ONLY\t14', 'ONLY\t13'),
			`x\n${stdout}`
		])
			refused({ stdout: text }, few);
		assert.equal(
			with_({ stdout: `\n${stdout.replaceAll('\n', '\r\n')}`, stderr: ' \n' }).code,
			0,
			'spaces around, and the line ends of Windows'
		);
	});
	const loud = canvas({ lua: () => ({ status: 1, stderr: 'why' }) });
	assert.deepEqual(loud.log.slice(-2), [observed().stdout, 'why']);
	const mute = canvas({ lua: () => ({ stdout: null, stderr: null }) });
	assert.equal(mute.log.length, 12, 'what is no text is not told');
});

test('the observers need the Lua of the host', () => {
	const none = canvas({ runtime: () => null });
	assert.deepEqual(
		[none.code, none.error],
		[1, ['Lua observer controls require the canonical host runtime']]
	);
	const broken = canvas({
		runtime() {
			throw new Error('luajit failed');
		}
	});
	assert.deepEqual([broken.code, broken.error], [1, ['luajit failed']]);
	const env = { A: '1' };
	let probed;
	canvas({
		env,
		runtime(spawn) {
			spawn('luajit', ['-m', '-p', 'macos_tooltip_canvas_test.py'], { encoding: 'x' });
			probed = true;
			return 'luajit';
		}
	});
	assert.ok(probed);
});

test('the canvas command ends with the status of its run, and reads nothing when required', () => {
	const command = (main) => {
		const process_ = fakeProcess({ env: {} });
		const calls = [];
		load(CANVAS, {
			main,
			process: process_,
			fakes: {
				child_process: { spawnSync: (...call) => (calls.push(call), { status: 1 }) },
				'./run-linux-lua.cjs': {}
			}
		});
		return [process_.exitCode, calls.length];
	};
	assert.deepEqual(
		[command(true), command(false)],
		[
			[1, 1],
			[undefined, 0]
		]
	);
});
