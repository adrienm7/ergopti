// tools/test/mutation/tools/test_runners/portable_compiler.test.js

/**
 * ==============================================================================
 * MODULE: The Compiler Of The Portable C Checks
 * DESCRIPTION:
 * How the installed MSVC is found, with which flags the cores are compiled so that no
 * assertion is compiled out, and that a compiler that failed is never a success.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { fakeProcess, load, tool } from '../lib/load-source.js';

const HANG = 77;
const loaded = (more = {}) =>
	load(tool('test', 'lib', 'portable-c-compiler.cjs'), {
		fakes: {
			fs: {},
			child_process: {},
			'./hang-bound.cjs': { HANG_BOUND_MS: HANG },
			...more.fakes
		},
		process: more.process
	}).exports;
const { compilePortable, resolveCompiler } = loaded();

/** Whether an error says this in its first line: what Node adds below varies. */
const says = (message) => (error) => {
	assert.equal(error.message.split('\n')[0], message);
	return true;
};

const VS = 'C:\\VS';
const FILES = 'C:\\Files';
const WHERE = `${FILES}\\Microsoft Visual Studio\\Installer\\vswhere.exe`;
const SETUP = `${VS}\\VC\\Auxiliary\\Build\\vcvars64.bat`;
const TOOLS = `${VS}\\Tools`;
const CL = `${TOOLS}\\bin\\Hostx64\\x64\\cl.exe`;
const SHELL = 'C:\\Windows\\cmd.exe';
const ENV = { 'ProgramFiles(x86)': FILES, ProgramFiles: 'C:\\Other', ComSpec: SHELL, path: 'old' };
const SET = `Path=new=1\r\nINCLUDE=inc\r\nLIB=lib\r\nVCToolsInstallDir=${TOOLS}\r\n=C:=x\r\nnothing`;

/** Finds MSVC on a machine that answers as told. */
function windows({ env = ENV, missing = [], where = `${VS}\r\n`, set = SET, end = {} } = {}) {
	const calls = [];
	const spawn = (...call) => {
		calls.push(call);
		const stdout = /vswhere/.test(call[0]) ? where : set;
		return { status: 0, signal: null, stdout, ...end };
	};
	const exists = (file) => !missing.includes(file);
	return { ...resolveCompiler({ platform: 'win32', env, spawn, exists }), calls };
}

test('the installed MSVC is found and its environment taken', () => {
	const { command, kind, env, calls } = windows();
	assert.deepEqual([command, kind], [CL, 'msvc']);
	const { path: _, ...rest } = ENV;
	assert.deepEqual(env, {
		...rest,
		...{ Path: 'new=1', INCLUDE: 'inc', LIB: 'lib', VCToolsInstallDir: TOOLS }
	});
	assert.deepEqual(calls, [
		[
			WHERE,
			[
				...['-latest', '-utf8', '-products', '*', '-requires'],
				'Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
				...['-property', 'installationPath']
			],
			{ encoding: 'utf8', env: ENV, windowsHide: true, timeout: HANG }
		],
		[
			SHELL,
			['/d', '/u', '/s', '/c', `""${SETUP}" >nul && set"`],
			{
				...{ encoding: 'utf16le', env: ENV, windowsHide: true },
				...{ windowsVerbatimArguments: true, timeout: HANG }
			}
		]
	]);
	const other = 'C:\\Other\\Microsoft Visual Studio\\Installer\\vswhere.exe';
	assert.equal(windows({ missing: [WHERE] }).calls[0][0], other);
	const { 'ProgramFiles(x86)': __, ...plain } = ENV;
	assert.equal(windows({ env: plain }).calls[0][0], other);
});

test('an MSVC that is not whole is refused, and says what is missing', () => {
	const shell = 'MSVC environment requires the actual system command interpreter.';
	const roots = 'MSVC environment did not publish its include, library and compiler roots.';
	const one = 'MSVC discovery must return exactly one installation.';
	const closed = 'MSVC environment script path is not a closed shell argument.';
	for (const [options, message] of [
		[{ env: {} }, 'MSVC discovery requires the installed Visual Studio vswhere.exe.'],
		[{ where: '' }, one],
		[{ where: 'C:\\A\nC:\\B' }, one],
		[{ missing: [SETUP] }, 'The installed MSVC x64 environment script is missing.'],
		[{ where: 'VS' }, closed],
		...['"', '%', '!'].map((character) => [{ where: `${VS}${character}x` }, closed]),
		[{ env: { ...ENV, ComSpec: undefined } }, shell],
		[{ env: { ...ENV, ComSpec: 'cmd.exe' } }, shell],
		[{ missing: [SHELL] }, shell],
		[{ set: SET.replace('INCLUDE=inc', '') }, roots],
		[{ set: SET.replace('LIB=lib', '') }, roots],
		[{ set: SET.replace(/VCTools.*/, '') }, roots],
		[{ missing: [CL] }, 'The installed x64 MSVC compiler is missing.'],
		[{ end: { status: 3 } }, `${WHERE} exited with 3.`],
		[{ end: { status: null, signal: 'SIGKILL' } }, `${WHERE} terminated by SIGKILL.`],
		[{ end: { error: new Error('ENOENT') } }, 'ENOENT']
	])
		assert.throws(() => windows(options), says(message));
});

test('a compiler that is named is taken as it is', () => {
	const literal = 'CC must be one literal executable path.';
	const of = (CC, more = {}) => resolveCompiler({ platform: 'win32', env: { CC, ...more } });
	for (const name of ['cl', 'CL.EXE', 'C:\\x\\cl.exe']) {
		const built = { INCLUDE: 'i', LIB: 'l' };
		assert.deepEqual(of(name, built), {
			...{ command: name, kind: 'msvc' },
			env: { CC: name, ...built }
		});
		for (const partial of [{}, { INCLUDE: 'i' }, { LIB: 'l' }])
			assert.throws(
				() => of(name, partial),
				says('An explicit MSVC CC requires its provisioned environment.')
			);
	}
	for (const name of ['gcc', 'clang-cl.exe', 'cl.exe.old'])
		assert.deepEqual(of(name), { command: name, kind: 'gnu', env: { CC: name } });
	for (const bad of ['a\nb', 'a\rb', 'a\0b', 4]) assert.throws(() => of(bad), says(literal));
	const plain = { command: 'cc', kind: 'gnu' };
	for (const env of [{}, { CC: '' }])
		assert.deepEqual(resolveCompiler({ platform: 'linux', env }), { ...plain, env });
	const host = loaded({ process: fakeProcess({ platform: 'darwin', env: { A: '1' } }) });
	assert.deepEqual(host.resolveCompiler(), { ...plain, env: { A: '1' } });
});

const SPEC = { sources: ['a.c', 'b.c'], binary: '/out/core', cwd: '/repo', sanitize: false };

/** Compiles with the calls told. */
function compiled(spec = {}, { env = {}, end = () => ({}) } = {}) {
	const calls = [];
	const spawn = (...call) => {
		calls.push(call);
		return { status: 0, signal: null, ...end(calls.length) };
	};
	compilePortable({ ...SPEC, ...spec }, { platform: 'linux', env, spawn });
	return calls;
}

test('a Unix compiler keeps the assertions and refuses every warning', () => {
	const options = { env: {}, stdio: 'inherit', windowsHide: true, timeout: HANG };
	const flags = ['-std=c11', '-Wall', '-Wextra', '-Werror', '-pedantic', '-UNDEBUG'];
	const files = ['a.c', 'b.c', '-o', '/out/core'];
	assert.deepEqual(compiled(), [
		['cc', ['--version'], { ...options, cwd: '/repo' }],
		['cc', [...flags, ...files], { ...options, cwd: '/out' }]
	]);
	assert.deepEqual(compiled({ sanitize: true })[1][1], [
		...flags,
		...['-fsanitize=address,undefined', '-fno-omit-frame-pointer'],
		...files
	]);
	for (const at of [1, 2])
		assert.throws(
			() => compiled({}, { end: (count) => (count === at ? { status: 2 } : {}) }),
			says('cc exited with 2.')
		);
	const calls = [];
	loaded({
		process: fakeProcess({ env: {} }),
		fakes: {
			child_process: { spawnSync: (...call) => (calls.push(call), { status: 0, signal: null }) }
		}
	}).compilePortable(SPEC);
	assert.equal(calls.length, 2);
});

test('MSVC keeps the assertions, whatever its implicit flags', () => {
	const env = { CC: 'cl', INCLUDE: 'i', LIB: 'l' };
	const options = { cwd: '/out', env, stdio: 'inherit', windowsHide: true, timeout: HANG };
	assert.deepEqual(compiled({}, { env }), [
		[
			'cl',
			[
				...['/nologo', '/TC', '/std:c11', '/W4', '/WX', '/O2', '/UNDEBUG'],
				...[`/Fo/out${path.sep}`, 'a.c', 'b.c', '/Fe/out/core']
			],
			options
		]
	]);
	assert.throws(
		() => compiled({ sanitize: true }, { env }),
		says('MSVC cannot provide the requested address+undefined sanitizer pair.')
	);
	for (const name of ['CL', '_CL_', 'cl'])
		assert.throws(
			() => compiled({}, { env: { ...env, [name]: '/DNDEBUG' } }),
			says('MSVC implicit flags must not override the strict assertion contract.')
		);
	for (const nothing of ['', undefined])
		assert.equal(compiled({}, { env: { ...env, CL: nothing } }).length, 1);
	assert.equal(compiled({}, { env: { CC: 'gcc', CL: '/DNDEBUG' } }).length, 2);
});
