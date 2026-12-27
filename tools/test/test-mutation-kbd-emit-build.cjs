// tools/test/test-mutation-kbd-emit-build.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard DLL Build Steps Test
 * DESCRIPTION:
 * The tool calls that turn a model into the four DLL images, with the tools
 * stood in for: each command line, the files the compiler reads, the images
 * returned, the message naming a missing or refusing tool, and the temporary
 * folder removed in every case.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { kbdDll } = require('../lib/layouts/generator.cjs');
const { loadWithTools } = require('./lib/mutation-kbd-emit-spawn.cjs');
const { minimalModel } = require('./lib/mutation-kbd-emit-model.cjs');
const Emit = kbdDll('emit-c.cjs');

const missing = { error: new Error('spawn ENOENT'), status: null };
const refused = { status: 1, stdout: 'out!', stderr: 'err!' };

// --- Which tools answer ---

/** toolchainAvailable() when `tool` gives `result` and the other tools succeed. */
function available(tool, result) {
	const { module, calls } = loadWithTools('build.cjs', (called) =>
		called === tool ? result : undefined
	);
	return { verdict: module.toolchainAvailable(), calls };
}

const all = available('none', undefined);
assert.equal(all.verdict, true);
assert.deepEqual(
	all.calls.map((call) => [call.tool, call.args]),
	['clang', 'llvm-rc', 'lld-link'].map((tool) => [tool, ['--version']])
);
for (const tool of ['clang', 'llvm-rc', 'lld-link'])
	assert.equal(available(tool, missing).verdict, false, `${tool} missing`);
assert.equal(available('clang', refused).verdict, false);
assert.equal(available('lld-link', refused).verdict, false);
assert.equal(available('llvm-rc', refused).verdict, true, 'llvm-rc has no --version');

// --- The four images ---

/** Runs buildDlls with a linker that writes the image named by /out:. */
function build(fail) {
	const seen = [];
	const { module, calls } = loadWithTools('build.cjs', (tool, args, options) => {
		if (!seen.length)
			for (const file of fs.readdirSync(options.cwd))
				seen.push([file, fs.readFileSync(path.join(options.cwd, file), 'utf8')]);
		const out = args.find((arg) => arg.startsWith('/out:'));
		if (out) fs.writeFileSync(path.join(options.cwd, out.slice(5)), `image ${out.slice(5)}`);
		return fail && fail(tool, args);
	});
	let result;
	let error;
	try {
		result = module.buildDlls(minimalModel());
	} catch (thrown) {
		error = thrown;
	}
	return { module, calls, seen, result, error };
}

const built = build();
assert.ifError(built.error);
const sources = {
	c: Emit.emitC(minimalModel()),
	rc: Emit.emitRc(minimalModel()),
	def: Emit.emitDef(minimalModel())
};
assert.deepEqual(built.result.sources, sources);
assert.deepEqual(Object.fromEntries(built.seen), {
	'mini.c': sources.c,
	'mini.rc': sources.rc,
	'mini.def': sources.def
});

const compile = (arch, triple, ...defines) => [
	'clang',
	[
		`--target=${triple}`,
		'-O2',
		'-ffreestanding',
		'-fno-builtin',
		'-fno-stack-protector',
		'-Werror',
		...defines,
		'-c',
		'mini.c',
		'-o',
		`mini_${arch}.obj`
	]
];
const link = (arch, machine) => [
	'lld-link',
	[
		'/dll',
		'/noentry',
		'/nodefaultlib',
		`/machine:${machine}`,
		'/subsystem:native',
		'/def:mini.def',
		'/Brepro',
		'/release',
		`/out:mini_${arch}.dll`,
		`mini_${arch}.obj`,
		'mini.res'
	]
];
assert.deepEqual(
	built.calls.map((call) => [call.tool, call.args]),
	[
		['llvm-rc', ['/C', '65001', '/FO', 'mini.res', 'mini.rc']],
		compile('x86', 'i686-pc-windows-msvc'),
		link('x86', 'X86'),
		compile('wow64', 'i686-pc-windows-msvc', '-DKBD_WOW64'),
		link('wow64', 'X86'),
		compile('x64', 'x86_64-pc-windows-msvc'),
		link('x64', 'X64'),
		compile('arm64', 'aarch64-pc-windows-msvc'),
		link('arm64', 'ARM64')
	]
);
const { cwd } = built.calls[0].options;
assert.match(path.basename(cwd), /^kbd-dll-/);
for (const call of built.calls) assert.deepEqual(call.options, { cwd, timeout: 120000 });
assert.ok(!fs.existsSync(cwd), 'the temporary folder is removed');
assert.deepEqual(
	Object.fromEntries(Object.entries(built.result.dlls).map(([a, b]) => [a, String(b)])),
	{
		x86: 'image mini_x86.dll',
		wow64: 'image mini_wow64.dll',
		x64: 'image mini_x64.dll',
		arm64: 'image mini_arm64.dll'
	}
);
assert.deepEqual(Object.keys(built.module.TARGETS), ['x86', 'wow64', 'x64', 'arm64']);
assert.deepEqual(built.module.TOOLS, { clang: 'clang', rc: 'llvm-rc', link: 'lld-link' });
assert.ok(Object.isFrozen(built.module.TARGETS) && Object.isFrozen(built.module.TOOLS));

// --- A missing or refusing tool is named, and nothing is left ---

const absent = build((tool) => (tool === 'clang' ? missing : undefined));
assert.equal(absent.error.message, 'kbd_dll_tool_missing: clang: spawn ENOENT');
assert.equal(absent.result, undefined);
assert.equal(absent.calls.length, 2);
assert.ok(!fs.existsSync(absent.calls[0].options.cwd));

const failed = build((tool) => (tool === 'llvm-rc' ? refused : undefined));
assert.equal(
	failed.error.message,
	'kbd_dll_tool_failed: llvm-rc /C 65001 /FO mini.res mini.rc\nout!err!'
);
assert.equal(failed.calls.length, 1);
assert.ok(!fs.existsSync(failed.calls[0].options.cwd));

// An invalid model runs no tool.
const idle = loadWithTools('build.cjs');
assert.throws(() => idle.module.buildDlls({ ...minimalModel(), lcid: '0000' }), /kbd_lcid/);
assert.equal(idle.calls.length, 0);

console.log('[OK] kbd build: tool calls, images and failures of the four DLLs');
