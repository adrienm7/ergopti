// tools/test/outside_lots/releases/runs/lua_provider_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Lua 5.4 Modules Run Test
 * DESCRIPTION:
 * The updater is proved in both Lua, and one of them has no native modules of its own:
 * they are built from a pinned source for the run. This goes through that build: what
 * each program is asked, what is lent, and what is held of it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { ELF, ROOT, linked, repo, sha256 } = require('../../support/native_run_world.cjs');
const {
	BOUND,
	COMMIT,
	NO_UNION,
	REFUSED,
	TREE,
	linux,
	prepare,
	provider,
	refuses,
	stepOf,
	vendorLog
} = require('../../support/lua_provider_world.cjs');

const WITNESS = repo('{tools.test}/fixtures/lua54-provider-entry.c');

/** Each program is asked its part, on the pinned source. */
function asksEachProgram({ directory, tools, started }) {
	const at = (name) => path.join(directory, name);
	const tool = (name) => path.join(tools, name);
	const git = (...args) => [tool('git'), ['-C', at('source'), ...args]];
	const python = (...args) => [tool('python3'), args];
	const meson = (...args) => python('-m', 'mesonbuild.mesonmain', ...args);
	const lua = (command) => [tool('lua5.4'), ['-e', command]];
	assert.deepEqual(
		started.map(({ command, args }) => [command, args]),
		[
			[
				tool('git'),
				['clone', '--no-checkout', '--', 'https://github.com/q66/cffi-lua.git', at('source')]
			],
			git('checkout', '--detach', COMMIT),
			git('rev-parse', 'HEAD'),
			git('rev-parse', 'HEAD^{tree}'),
			git('status', '--porcelain', '--untracked-files=all'),
			git('ls-files', '-z'),
			python('-c', 'import mesonbuild,os; print(os.path.dirname(mesonbuild.__file__))'),
			[tool('pkg-config'), ['--modversion', 'lua5.4']],
			meson(
				...['setup', at('build'), at('source'), '-Dlua_version=5.4'],
				...[`-Dlua_path=${tool('lua5.4')}`, '-Dtests=true', '-Dlibffi=auto']
			),
			meson('compile', '-C', at('build')),
			meson('test', '-C', at('build'), '--print-errorlogs', '--no-rebuild'),
			lua(
				'local ffi=require("cffi"); io.write(ffi.abi("unionval") and "unionval=true\\n" or "unionval=false\\n")'
			),
			[tool('pkg-config'), ['--cflags', '--libs', 'lua5.4']],
			[
				tool('cc'),
				[
					...[path.join(ROOT, WITNESS), '-o', at('native-entry-witness')],
					...['-I/usr/include/lua5.4', '-llua5.4', '-ldl']
				]
			],
			[at('native-entry-witness'), [at('build/cffi.so')]],
			lua(
				'local ffi=require("ffi"); assert(type(ffi)=="table"); local a=assert(package.loadlib(os.getenv("ERGOPTI_PROVIDER_MODULE"),"luaopen_cffi")); local b=assert(package.loadlib(os.getenv("ERGOPTI_PROVIDER_MODULE"),"luaopen_ffi")); assert(rawequal(a,b)); io.write("Native Lua54 provider: genuine ffi entry\\n")'
			)
		]
	);
}

/** Each program has its place, its time and its environment. */
function ownsEachProgram({ directory, tools, started }) {
	const at = (name) => path.join(directory, name);
	const tool = (name) => path.join(tools, name);
	const cpath = `${at('build')}/?.so;;`;
	const compilers = {
		CXX: tool('c++'),
		CC: tool('cc'),
		PKG_CONFIG: tool('pkg-config'),
		NINJA: tool('ninja')
	};
	const paths = { LUA_CPATH: cpath, LUA_CPATH_5_4: cpath };
	const base = { PATH: `relative:${tools}`, KEPT: 'yes' };
	const more = {
		setup: compilers,
		compile: compilers,
		test: compilers,
		feature: { ...compilers, ...paths },
		ffi: { ...compilers, ...paths, ERGOPTI_PROVIDER_MODULE: at('build/cffi.so') }
	};
	for (const phase of started) {
		const step = stepOf(phase);
		assert.deepEqual(phase.env, { ...base, ...more[step] }, step);
		assert.equal(phase.cwd, directory);
		assert.equal(phase.budgetMs, ['compile', 'test'].includes(step) ? 180000 : 120000, step);
		assert.equal(phase.allowFailure, step === 'clone' ? true : undefined);
	}
}

/** What is lent is told by its digest, its tests and its source. */
function lendsWhatItBuilt({ directory, lent, said }) {
	const at = (name) => path.join(directory, name);
	const cpath = `${at('build')}/?.so;;`;
	const { current: _current, ...told } = lent;
	assert.deepEqual(told, {
		cpath,
		vendor: { passed: 22, vendor_optional_skipped: 1, registered: 23 },
		sha256: sha256(Buffer.concat([ELF, Buffer.from('module')])),
		commit: COMMIT,
		tree: TREE
	});
	assert.ok(Object.isFrozen(lent));
	assert.equal(fs.readFileSync(at('source/meson.build'), 'utf8'), BOUND);
	assert.equal(fs.statSync(at('build/ffi.so')).ino, fs.statSync(at('build/cffi.so')).ino);
	assert.equal(fs.statSync(directory).mode & 0o777, 0o700);
	assert.deepEqual(said, []);
}

/** What is lent is held to its digest as long as it is used. */
function holdsWhatItLent({ directory, tools, meson, lent }) {
	const at = (name) => path.join(directory, name);
	const tool = (name) => path.join(tools, name);
	const { current } = lent;
	current();
	for (const file of [
		...['build/cffi.so', 'build/tests/libtestlib.so', 'native-entry-witness'].map(at),
		...['source/meson.build', 'source/code/ffi.cc', 'build/meson-logs/testlog.json'].map(at),
		...['main.py', 'inner/more.py'].map((name) => path.join(meson, name)),
		...['git', 'python3', 'ninja', 'pkg-config', 'c++', 'cc', 'lua5.4'].map(tool)
	]) {
		const bytes = fs.readFileSync(file);
		fs.appendFileSync(file, 'more');
		assert.throws(() => current(), { message: REFUSED }, file);
		fs.writeFileSync(file, bytes);
		current();
	}
	fs.chmodSync(tool('ninja'), 0o644);
	assert.throws(() => current(), /^Error: EACCES/);
	fs.chmodSync(tool('ninja'), 0o755);
	fs.appendFileSync(path.join(meson, 'data.txt'), 'more');
	current();
	linked(at('source/code/ffi.cc'));
	assert.throws(() => current(), { message: REFUSED }, 'a link to the same bytes');
	fs.renameSync(at('source/code/ffi.cc-real'), at('source/code/ffi.cc'));
	const alias = at('build/ffi.so');
	const bytes = fs.readFileSync(alias);
	fs.rmSync(alias);
	fs.writeFileSync(alias, bytes);
	assert.throws(() => current(), { message: REFUSED }, 'a copy is not the same library');
}

linux('a green build lends the modules of the pinned source, once tested', async () => {
	await prepare({}, (world) => {
		for (const holds of [asksEachProgram, ownsEachProgram, lendsWhatItBuilt, holdsWhatItLent])
			holds(world);
	});
});

linux('the time is looked at around each program, and around each long reading', async () => {
	const { started, asked } = await prepare();
	const before = started.map((phase) => phase.asked);
	const looks = before.map((count, index) => (before[index + 1] ?? asked) - count);
	const [read, meson, compiled, tested, entries] = [
		'ls-files',
		'meson',
		'compile',
		'feature',
		'entries'
	].map((step) => looks[started.findIndex((phase) => stepOf(phase) === step)]);
	// Two before a program and two after it, two more around what is read in between.
	assert.deepEqual([read, meson, tested, entries], [8, 8, 6, 8]);
	assert.deepEqual([looks[0], compiled, looks.at(-1)], [4, 4, 4]);
});

linux('a library that returns unions is told, and tested so', async () => {
	const union = (log) => ({
		feature: () => ({ stdout: 'unionval=true\n' }),
		test: (_phase, { directory }) =>
			void fs.writeFileSync(path.join(directory, 'build/meson-logs/testlog.json'), log)
	});
	await prepare({ changes: union(vendorLog(true)) }, ({ lent }) =>
		assert.deepEqual(lent.vendor, { passed: 23, vendor_optional_skipped: 0, registered: 23 })
	);
	await refuses({ changes: union(vendorLog()) }, 'feature', /union ABI true$/);
	// Only a 64-bit Intel Linux is known not to return them.
	for (const [name, value] of [
		['platform', 'freebsd'],
		['arch', 'arm64']
	]) {
		const real = process[name];
		Object.defineProperty(process, name, { value });
		try {
			await refuses({}, 'feature');
			await prepare({ changes: union(vendorLog(true)) });
		} finally {
			Object.defineProperty(process, name, { value: real });
		}
	}
});

linux('the tests of the source all ran as expected', async () => {
	const log = (text) => ({
		changes: {
			test: (_phase, { directory }) =>
				void fs.writeFileSync(path.join(directory, 'build/meson-logs/testlog.json'), text)
		}
	});
	const row = (name, change) =>
		vendorLog(false, (one) => (one.name === name ? { ...one, ...change } : one));
	const [first] = provider.TEST_NAMES;
	const seen = (name, result) => `${REFUSED} vendor test "${name}" ${result}, union ABI false`;
	await refuses(log(vendorLog().trimEnd()), 'feature');
	await refuses(log(row(first, { result: 'FAIL' })), 'feature', seen(first, 'FAIL/0'));
	await refuses(log(row(first, { returncode: 1 })), 'feature', seen(first, 'OK/1'));
	await refuses(log(row(NO_UNION, { result: 'OK' })), 'feature', seen(NO_UNION, 'OK/77'));
	await refuses(log(row(NO_UNION, { returncode: 0 })), 'feature', seen(NO_UNION, 'SKIP/0'));
	await refuses(log(`${vendorLog()}null\n`), 'feature');
	await refuses(log(vendorLog().replace(/^.*\n/, 'null\n')), 'feature');
	await refuses(log(vendorLog().replace(/^.*\n/, '[]\n')), 'feature');
	await refuses(log(vendorLog().replace(/^.*\n/, '7\n')), 'feature');
	for (const name of ['another', 7, provider.TEST_NAMES[1], `cffi-lua:${first}`])
		await refuses(log(row(first, { name })), 'feature', /vendor test name/);
	const prefixed = vendorLog(false, (one) => ({ ...one, name: `cffi-lua:${one.name}` }));
	await prepare(log(prefixed));
	await refuses({
		changes: {
			test(_phase, { directory }) {
				const file = path.join(directory, 'build/meson-logs/testlog.json');
				fs.renameSync(file, `${file}-real`);
				fs.symlinkSync(`${file}-real`, file);
			}
		}
	});
});

linux('a clone that ends badly is tried again twice, from nothing', async () => {
	const failing = (times, answer) => {
		let left = times;
		return { changes: { clone: () => (left-- > 0 ? answer : undefined) } };
	};
	const answer = { status: 128, stderr: `first\nunable to access ${'x'.repeat(200)}\n` };
	const told = `unable to access ${'x'.repeat(200)}`.slice(0, 200);
	const retry = (count) => `[RETRY] cffi-lua clone exited 128 (${told}); retry ${count}/2`;
	for (const times of [1, 2]) {
		const { said, started } = await prepare(failing(times, answer));
		assert.deepEqual(said, [1, 2].slice(0, times).map(retry));
		const clones = started.filter((phase) => stepOf(phase) === 'clone');
		assert.deepEqual(
			clones.map(({ allowFailure }) => allowFailure),
			[true, true, false].slice(0, times + 1)
		);
	}
	const silent = await prepare(failing(1, { status: 1 }));
	assert.deepEqual(silent.said, ['[RETRY] cffi-lua clone exited 1; retry 1/2']);
	for (const odd of [{ status: 0, error: 'late' }, { signal: 'SIGKILL' }]) {
		const { said } = await prepare(failing(1, odd));
		assert.equal(said.length, 1);
	}
	await refuses(failing(3, { refused: 'the clone failed' }), 'clone', 'the clone failed');
	const { cloneWithRetry } = provider;
	const ports = { attempt: async () => ({ status: 0 }), discard() {}, log() {} };
	assert.deepEqual(await cloneWithRetry(ports), { status: 0 });
	for (const name of Object.keys(ports))
		await assert.rejects(cloneWithRetry({ ...ports, [name]: undefined }), { message: REFUSED });
});

linux('the modules of the caller follow the lent ones', async () => {
	const { lent } = await prepare({ env: { LUA_CPATH_5_4: '/own/?.so', LUA_CPATH: '/other' } });
	assert.match(lent.cpath, /\/lua54-native-provider\/build\/\?\.so;\/own\/\?\.so$/);
	const { providerCpath } = provider;
	assert.equal(providerCpath('/b', undefined), '/b/?.so;;');
	for (const [build, own] of [
		[undefined],
		['relative'],
		['/b;c'],
		['/b\n'],
		['/b\r'],
		['/b\0'],
		['/b', ''],
		['/b', 7],
		['/b', '/c\n'],
		['/b', '/c\r'],
		['/b', '/c\0']
	])
		assert.throws(() => providerCpath(build, own), { message: REFUSED });
	for (const options of [{ child: undefined }, { current: undefined }, { sourceRoot: 'relative' }])
		await refuses({ options });
	await assert.rejects(
		provider.prepareLua54Provider({ child() {}, current() {}, work: 'x', sourceRoot: ROOT }),
		{
			message: REFUSED
		}
	);
});
