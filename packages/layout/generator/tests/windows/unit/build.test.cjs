// packages/layout/generator/tests/windows/unit/build.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout DLL Build Tests
 * DESCRIPTION:
 * Pins how the build drives the LLVM tools, with fake tools (see
 * lib/build-fixtures.cjs): the exact arguments of each image, the sources
 * written, the images returned, the temporary directory removed whatever
 * happens, a missing or failing tool, and when the toolchain is available.
 * Windows skips the tests that start a tool: no script can stand in for one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { test } = require('node:test');
const Build = require('../../../src/windows/kbd-dll/build.cjs');
const { NO_FAKE_TOOLS, withFakeTools } = require('../../common/unit/lib/build-fixtures.cjs');
const { MINIMAL_C } = require('../../common/unit/lib/emit-c-expected.cjs');
const { bannerFile, emptyModel } = require('../../common/unit/lib/emit-c-fixtures.cjs');

const skip = NO_FAKE_TOOLS;

// Three tools that only answer.
const ANSWERING = { clang: 'exit 0', 'llvm-rc': 'exit 0', 'lld-link': 'exit 0' };

/** The arguments of one compile, from its target and its own defines. */
const compile = (triple, defines, object) => [
	`--target=${triple}`,
	// Optimised, without a C library or a stack guard to call, and no warning let through.
	'-O2',
	'-ffreestanding',
	'-fno-builtin',
	'-fno-stack-protector',
	'-Werror',
	...defines,
	'-c',
	'ergopti.c',
	'-o',
	object
];

/** The arguments of one link, from its machine and the image's file name. */
const link = (machine, image) => [
	// A DLL with no entry point and no CRT, native, reproducible and checksummed.
	'/dll',
	'/noentry',
	'/nodefaultlib',
	`/machine:${machine}`,
	'/subsystem:native',
	'/def:ergopti.def',
	'/Brepro',
	'/release',
	`/out:${image}.dll`,
	`${image}.obj`,
	'ergopti.res'
];

test('the build compiles the resources once, then compiles and links each image', { skip }, () => {
	withFakeTools({}, ({ calls }) => {
		Build.buildDlls(emptyModel());
		assert.deepEqual(
			calls().map(({ tool, args }) => [tool, args]),
			[
				// The script is UTF-8, code page 65001.
				['llvm-rc', ['/C', '65001', '/FO', 'ergopti.res', 'ergopti.rc']],
				['clang', compile('i686-pc-windows-msvc', [], 'ergopti_x86.obj')],
				['lld-link', link('X86', 'ergopti_x86')],
				// The SysWOW64 image is the 32-bit one with 64-bit table pointers.
				['clang', compile('i686-pc-windows-msvc', ['-DKBD_WOW64'], 'ergopti_wow64.obj')],
				['lld-link', link('X86', 'ergopti_wow64')],
				['clang', compile('x86_64-pc-windows-msvc', [], 'ergopti_x64.obj')],
				['lld-link', link('X64', 'ergopti_x64')],
				['clang', compile('aarch64-pc-windows-msvc', [], 'ergopti_arm64.obj')],
				['lld-link', link('ARM64', 'ergopti_arm64')]
			]
		);
	});
});

test('every tool runs in one new directory of the temporary directory', { skip }, () => {
	withFakeTools({}, ({ calls, temp }) => {
		Build.buildDlls(emptyModel());
		Build.buildDlls(emptyModel());
		const directories = [...new Set(calls().map(({ cwd }) => cwd))];
		assert.equal(calls().length, 18);
		assert.equal(directories.length, 2);
		for (const directory of directories) {
			assert.equal(path.dirname(directory), temp);
			// A directory a killed build leaves behind says where it comes from.
			assert.match(path.basename(directory), /^kbd-dll-/);
		}
	});
});

test('the build writes the three sources, and returns them with the images', { skip }, () => {
	withFakeTools({}, ({ seen }) => {
		const { sources, dlls } = Build.buildDlls(emptyModel());
		assert.deepEqual(Object.keys(sources).sort(), ['c', 'def', 'rc']);
		assert.equal(bannerFile(sources.c), MINIMAL_C);
		assert.match(sources.rc, /^\/\/ ergopti\.rc: .*\nSTRINGTABLE\n/);
		assert.equal(sources.def, 'LIBRARY ergopti\nEXPORTS\n\tKbdLayerDescriptor @1\n');
		assert.deepEqual(seen(), {
			'ergopti.c': sources.c,
			'ergopti.rc': sources.rc,
			'ergopti.def': sources.def
		});
		// The fake linker names the object it linked; 0xff is no UTF-8, so an image
		// read as text would not come back whole.
		const image = (name) =>
			Buffer.concat([Buffer.from('image'), Buffer.from([0xff]), Buffer.from(` of object ${name}`)]);
		assert.deepEqual(dlls, {
			x86: image('ergopti_x86.obj'),
			wow64: image('ergopti_wow64.obj'),
			x64: image('ergopti_x64.obj'),
			arm64: image('ergopti_arm64.obj')
		});
	});
});

test('the temporary directory is removed after a success and after a failure', { skip }, () => {
	withFakeTools({}, ({ left, calls }) => {
		Build.buildDlls(emptyModel());
		assert.equal(calls().length, 9);
		assert.deepEqual(left(), []);
	});
	withFakeTools({ 'lld-link': 'exit 1' }, ({ left, calls }) => {
		assert.throws(() => Build.buildDlls(emptyModel()), /^Error: kbd_dll_tool_failed: lld-link /);
		assert.equal(calls().length, 3);
		assert.deepEqual(left(), []);
	});
});

test('a directory already gone does not hide the failure of the tool', { skip }, () => {
	withFakeTools({ 'llvm-rc': 'mv "$BUILDS"/kbd-dll-* "$AWAY"\nexit 1' }, ({ left }) => {
		assert.throws(() => Build.buildDlls(emptyModel()), /^Error: kbd_dll_tool_failed: llvm-rc /);
		assert.deepEqual(left(), []);
	});
});

test('a missing tool is named, and stops the build', { skip }, () => {
	const cases = [
		['llvm-rc', []],
		['clang', ['llvm-rc']],
		['lld-link', ['llvm-rc', 'clang']]
	];
	for (const [tool, before] of cases)
		withFakeTools({ [tool]: null }, ({ calls, left }) => {
			assert.throws(() => Build.buildDlls(emptyModel()), {
				message: `kbd_dll_tool_missing: ${tool}: spawnSync ${tool} ENOENT`
			});
			assert.deepEqual(
				calls().map((call) => call.tool),
				before
			);
			assert.deepEqual(left(), []);
		});
});

test('a failing tool is reported with its command and both its outputs', { skip }, () => {
	const failing = "echo 'on stdout: é'\necho 'on stderr: é' >&2\nexit 3";
	withFakeTools({ 'llvm-rc': failing }, ({ calls }) => {
		assert.throws(() => Build.buildDlls(emptyModel()), {
			message:
				'kbd_dll_tool_failed: llvm-rc /C 65001 /FO ergopti.res ergopti.rc\n' +
				'on stdout: é\non stderr: é\n'
		});
		assert.equal(calls().length, 1);
	});
});

test('an invalid model is refused before any tool runs', { skip }, () => {
	withFakeTools({}, ({ calls, left }) => {
		assert.throws(() => Build.buildDlls(emptyModel({ lcid: '40c' })), { code: 'kbd_lcid' });
		assert.deepEqual(calls(), []);
		assert.deepEqual(left(), []);
	});
});

test('the toolchain is available when the three tools answer', { skip }, () => {
	withFakeTools(ANSWERING, ({ calls }) => {
		assert.equal(Build.toolchainAvailable(), true);
		assert.deepEqual(
			calls()
				.map(({ tool, args }) => [tool, ...args])
				.sort(),
			[
				['clang', '--version'],
				['lld-link', '--version'],
				['llvm-rc', '--version']
			]
		);
	});
});

test('llvm-rc may refuse --version, clang and lld-link may not', { skip }, () => {
	// llvm-rc knows no --version and answers with an error: it is there all the same.
	const cases = [
		['llvm-rc', true],
		['clang', false],
		['lld-link', false]
	];
	for (const [tool, available] of cases)
		withFakeTools({ ...ANSWERING, [tool]: 'exit 1' }, () => {
			assert.equal(Build.toolchainAvailable(), available, tool);
		});
});

test('the toolchain is not available when one tool is missing', { skip }, () => {
	for (const tool of Object.keys(ANSWERING))
		withFakeTools({ ...ANSWERING, [tool]: null }, () => {
			assert.equal(Build.toolchainAvailable(), false, tool);
		});
});

test('the build names its tools and one target per image', () => {
	assert.deepEqual(Build.TOOLS, { clang: 'clang', rc: 'llvm-rc', link: 'lld-link' });
	assert.deepEqual(Object.keys(Build.TARGETS), ['x86', 'wow64', 'x64', 'arm64']);
});
