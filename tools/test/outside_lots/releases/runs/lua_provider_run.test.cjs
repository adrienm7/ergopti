// tools/test/outside_lots/releases/runs/lua_provider_run.test.cjs

/**
 * ==============================================================================
 * MODULE: Native Lua 5.4 Modules Run Test
 * DESCRIPTION:
 * The updater is proved in both Lua, and one of them has no native modules of its
 * own: they are built from a pinned source for the run. This goes through that
 * build with doubles in place of the programs: what each is asked, what is lent,
 * and that no other source, tool, test result or library is ever lent.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ELF, ROOT, movedPlaces, program, sha256 } = require('../../support/native_run_world.cjs');

const PROVIDER = require.resolve('../../../prepare-linux-lua54-native-provider.cjs');
const provider = require(PROVIDER);
const COMMIT = '2621884230c9072ad77f7379609b74c9d6dbeb86';
const TREE = '016c13e960e1776898fd49322f70e2e849339ad1';
const PINNED = {
	before: '011b150827402869c5f2d742868510644f92c6abdafd0dfd1fa87e350601241c',
	after: '7172cb0c5e29f0ac3469ea4cbdc7b4c64f2ca87017b7ddfb0cb33ff83121d0dc'
};
const TARGET = "    cffi = shared_module('cffi',\n        cffi_src,\n";
const LINK = "        link_args: ['-Wl,--defsym=luaopen_ffi=luaopen_cffi'],\n";
const RECIPE = `project('cffi-lua')\n${TARGET}    )\n`;
const BOUND = RECIPE.replace(TARGET, TARGET + LINK);
const REFUSED = 'Pinned native Lua54 provider prerequisite refused.';
const WITNESS = 'tools/test/fixtures/lua54-provider-entry.c';
const SAME = 'Native Lua54 provider: same nonnull dynamic entries\n';
const GENUINE = 'Native Lua54 provider: genuine ffi entry\n';

/**
 * Lets a small recipe stand for the pinned one, which is not in the repository:
 * it alone has the pinned digest, and its bound form the other one.
 */
function pinnedRecipe(act, digests = [PINNED.before, PINNED.after]) {
	const { createHash } = crypto;
	const known = new Map([
		[RECIPE, digests[0]],
		[BOUND, digests[1]]
	]);
	crypto.createHash = (name) => {
		const hash = createHash(name);
		let told;
		const double = {
			update(bytes) {
				told = known.get(bytes.toString());
				hash.update(bytes);
				return double;
			},
			digest: (form) => told ?? hash.digest(form)
		};
		return double;
	};
	const back = () => (crypto.createHash = createHash);
	return Promise.resolve().then(act).finally(back);
}

const NO_UNION = 'unions by value';
/** The test log of the source, as Meson writes it. */
function vendorLog(union = false, change = (row) => row) {
	return provider.TEST_NAMES.map((name) =>
		change(
			name === NO_UNION && !union
				? { name, result: 'SKIP', returncode: 77 }
				: { name, result: 'OK', returncode: 0 }
		)
	)
		.map((row) => `${JSON.stringify(row)}\n`)
		.join('');
}

/** The step of the preparation a started program is. */
function stepOf({ command, args }) {
	const name = path.basename(command);
	if (name === 'git') {
		for (const step of ['clone', 'checkout', 'status', 'ls-files'])
			if (args.includes(step)) return step;
		return args.includes('HEAD') ? 'head' : 'tree';
	}
	if (name === 'python3') return args[0] === '-c' ? 'meson' : args[2];
	if (name === 'pkg-config') return args[0] === '--modversion' ? 'version' : 'flags';
	if (name === 'cc') return 'witness';
	if (name === 'native-entry-witness') return 'entries';
	return args[1].includes('unionval') ? 'feature' : 'ffi';
}

/** What each program lays down and answers; `changes` replaces or completes a step. */
function programs(world, changes = {}) {
	const build = path.join(world.directory, 'build');
	const steps = {
		clone({ args }) {
			const source = args.at(-1);
			fs.mkdirSync(path.join(source, 'src'), { recursive: true });
			fs.writeFileSync(path.join(source, 'meson.build'), RECIPE);
			fs.writeFileSync(path.join(source, 'src/ffi.cc'), 'code');
		},
		checkout: () => {},
		head: () => ({ stdout: `${COMMIT}\n` }),
		tree: () => ({ stdout: `${TREE}\n` }),
		status: () => {},
		'ls-files': () => ({ stdout: 'meson.build\0src/ffi.cc\0' }),
		meson: () => ({ stdout: `${world.meson}\n` }),
		version: () => ({ stdout: '5.4.6\n' }),
		setup: () => {},
		compile() {
			program(build, 'cffi.so', 'module');
			program(path.join(build, 'tests'), 'libtestlib.so');
		},
		test() {
			fs.mkdirSync(path.join(build, 'meson-logs'));
			fs.writeFileSync(path.join(build, 'meson-logs/testlog.json'), vendorLog());
		},
		feature: () => ({ stdout: 'unionval=false\n' }),
		flags: () => ({ stdout: '-I/usr/include/lua5.4  -llua5.4\n' }),
		witness({ args }) {
			const file = args[args.indexOf('-o') + 1];
			program(path.dirname(file), path.basename(file));
		},
		entries: () => ({ stdout: SAME }),
		ffi: () => ({ stdout: GENUINE })
	};
	return (phase) => {
		const step = stepOf(phase);
		const answer = steps[step](phase);
		return { stdout: '', stderr: '', ...(changes[step]?.(phase, world, answer) ?? answer) };
	};
}

/** Prepares the modules in a folder of their own. */
async function prepare(given = {}, act = () => {}) {
	const { changes, env = {}, options = {}, before = () => {}, digests } = given;
	const work = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'ergopti-lua-provider-'));
	const tools = path.join(work, 'tools');
	const world = {
		work,
		tools,
		directory: path.join(work, 'lua54-native-provider'),
		meson: path.join(work, 'mesonbuild'),
		started: [],
		asked: 0
	};
	for (const name of ['git', 'python3', 'ninja', 'pkg-config', 'c++', 'other-c++', 'cc', 'lua5.4'])
		program(tools, name, name);
	fs.mkdirSync(path.join(world.meson, 'inner'), { recursive: true });
	fs.writeFileSync(path.join(world.meson, 'main.py'), '');
	fs.writeFileSync(path.join(world.meson, 'inner/more.py'), '');
	fs.writeFileSync(path.join(world.meson, 'data.txt'), '');
	const answer = programs(world, changes);
	const { error } = console;
	world.said = [];
	console.error = (line) => world.said.push(line);
	const back = movedPlaces((name) =>
		name === '/usr/bin/python3' ? path.join(tools, 'python3') : name
	);
	try {
		await before(world);
		await pinnedRecipe(async () => {
			world.lent = await provider.prepareLua54Provider({
				async child(command, args, phaseEnv, cwd, budgetMs, allowFailure) {
					const phase = { command, args, env: phaseEnv, cwd, budgetMs, allowFailure };
					phase.asked = world.asked;
					world.started.push(phase);
					const result = await answer(phase);
					if (result.refused) throw new Error(result.refused);
					return { status: 0, signal: null, error: null, ...result };
				},
				current: () => (world.asked += 1),
				env: { PATH: `relative:${tools}`, KEPT: 'yes', ...env },
				work,
				lua54: path.join(tools, 'lua5.4'),
				compiler: path.join(tools, 'cc'),
				sourceRoot: ROOT,
				...options
			});
			await act(world);
		}, digests);
		return world;
	} finally {
		back();
		console.error = error;
		fs.rmSync(work, { recursive: true, force: true });
	}
}

const linux = (name, act) =>
	test(name, { skip: process.platform !== 'linux' || process.arch !== 'x64' }, act);
/** Nothing is lent; the last program started was this one, when one is told. */
async function refuses(given, last, reason = REFUSED) {
	const seen = {};
	await assert.rejects(
		prepare({
			...given,
			before(world) {
				Object.assign(seen, { world });
				return given.before?.(world);
			}
		}),
		(error) => {
			if (reason instanceof RegExp) assert.match(error.message, reason);
			else assert.equal(error.message, reason);
			return true;
		}
	);
	if (last) assert.equal(stepOf(seen.world.started.at(-1)), last);
}
const answered = (step, answer) => ({ changes: { [step]: () => answer } });

linux('a green build lends the modules of the pinned source, once tested', async () => {
	await prepare({}, (world) => {
		const { directory, tools, started, lent } = world;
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
		const { current, ...told } = lent;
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
		assert.deepEqual(world.said, []);

		// What is lent is held to its digest as long as it is used.
		current();
		for (const file of [
			...['build/cffi.so', 'build/tests/libtestlib.so', 'native-entry-witness'].map(at),
			...['source/meson.build', 'source/src/ffi.cc', 'build/meson-logs/testlog.json'].map(at),
			...['main.py', 'inner/more.py'].map((name) => path.join(world.meson, name)),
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
		fs.appendFileSync(path.join(world.meson, 'data.txt'), 'more');
		current();
		const alias = at('build/ffi.so');
		const bytes = fs.readFileSync(alias);
		fs.rmSync(alias);
		fs.writeFileSync(alias, bytes);
		assert.throws(() => current(), { message: REFUSED }, 'a copy is not the same library');
	});
});

linux('the time is looked at around each program', async () => {
	await prepare({}, ({ started, asked }) => {
		const before = started.map((phase) => phase.asked);
		assert.ok(before[0] >= 4);
		before.slice(1).forEach((count, index) => assert.ok(count - before[index] >= 4, String(index)));
		assert.ok(asked - before.at(-1) >= 4);
	});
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

linux('the source is the pinned one, whole and clean', async () => {
	for (const [step, answer, last] of [
		['head', { stdout: `${TREE}\n` }, 'status'],
		['head', { stdout: COMMIT }, 'status'],
		['tree', { stdout: `${COMMIT}\n` }, 'status'],
		['status', { stdout: '?? new\n' }, 'status'],
		...[
			'',
			'\0',
			'meson.build',
			'meson.build\0src/ffi.cc',
			'meson.build\0meson.build\0',
			'../work\0',
			'src/../../x\0',
			'src/.git/config\0',
			'src\0'
		].map((stdout) => ['ls-files', { stdout }, 'ls-files'])
	])
		await refuses(answered(step, answer), last);
	await refuses(
		{
			changes: {
				'ls-files': ({ args }) => ({ stdout: `${path.join(args[1], 'meson.build')}\0` })
			}
		},
		'ls-files'
	);
	for (const digests of [
		['0'.repeat(64), PINNED.after],
		[PINNED.before, '0'.repeat(64)]
	])
		await refuses({ digests }, 'ls-files');
	const linked = ({ args }) => {
		const file = path.join(args[1], 'meson.build');
		fs.renameSync(file, `${file}-real`);
		fs.symlinkSync(`${file}-real`, file);
	};
	await refuses({ changes: { 'ls-files': (phase) => void linked(phase) } }, 'ls-files');
	for (const step of ['setup', 'compile', 'test', 'witness'])
		await refuses(
			{
				changes: {
					[step]: (_phase, { directory }) =>
						fs.appendFileSync(path.join(directory, 'source/src/ffi.cc'), 'more')
				}
			},
			step
		);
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

linux('each tool is a program, found by an absolute path', async () => {
	const spoiled = (name, act) => ({ before: ({ tools }) => act(path.join(tools, name)) });
	for (const name of ['git', 'python3', 'ninja', 'pkg-config', 'c++'])
		for (const act of [
			(file) => fs.rmSync(file),
			(file) => fs.chmodSync(file, 0o644),
			(file) => fs.writeFileSync(file, 'text')
		]) {
			const given = spoiled(name, act);
			const seen = [];
			await assert.rejects(
				prepare({ ...given, changes: { clone: () => void seen.push('clone') } }),
				{ message: REFUSED },
				name
			);
			assert.deepEqual(seen, []);
		}
	for (const name of ['cc', 'lua5.4'])
		await refuses(spoiled(name, (file) => fs.writeFileSync(file, 'text')));
	const { started } = await prepare({ env: { CXX: 'other-c++' } });
	assert.equal(path.basename(started.find((one) => stepOf(one) === 'setup').env.CXX), 'other-c++');
	for (const CXX of ['c++\n', 'c++\r', 'c++\0', 7]) await refuses({ env: { CXX } });
	// A link to a program is the program it leads to.
	const linked = await prepare(
		spoiled('ninja', (file) => {
			fs.renameSync(file, `${file}-real`);
			fs.symlinkSync(`${file}-real`, file);
		})
	);
	assert.match(linked.started.find((one) => stepOf(one) === 'setup').env.NINJA, /ninja-real$/);
	const relative = {};
	await refuses({
		env: {
			get PATH() {
				return relative.path;
			}
		},
		before: ({ tools }) => (relative.path = path.relative(process.cwd(), tools))
	});
});

linux('Meson is a folder of plain Python files', async () => {
	for (const stdout of ['mesonbuild\n', '/nowhere', ' /nowhere\n', ''])
		await refuses(answered('meson', { stdout }), 'meson');
	await refuses(answered('meson', { stdout: '/nowhere\n' }), 'meson', /^ENOENT/);
	const world = (act) => ({ before: ({ meson }) => act(meson) });
	await refuses(
		world((meson) => fs.symlinkSync('main.py', path.join(meson, 'link.py'))),
		'meson'
	);
	await refuses(
		world((meson) => {
			fs.renameSync(meson, `${meson}-real`);
			fs.symlinkSync(`${meson}-real`, meson);
		}),
		'meson'
	);
	await refuses(
		world((meson) => {
			fs.rmSync(meson, { recursive: true });
			fs.writeFileSync(meson, '');
		}),
		'meson'
	);
	await refuses(
		world((meson) => {
			fs.rmSync(path.join(meson, 'main.py'));
			fs.rmSync(path.join(meson, 'inner/more.py'));
		}),
		'meson'
	);
});

linux('the library is built for this Lua, with flags that are flags', async () => {
	for (const stdout of ['5.3.6\n', '5.4\n', '5.4.6', 'a5.4.6\n', '5.4.6-rc\n'])
		await refuses(answered('version', { stdout }), 'version');
	for (const stdout of ['unionval=other\n', 'unionval=false'])
		await refuses(answered('feature', { stdout }), 'feature');
	await refuses(answered('feature', { stdout: 'unionval=false\n', stderr: 'x' }), 'feature');
	for (const flags of ['-O2', '-I', 'x-I/a', '-I/a -o /b', '-pthreads', ''])
		await refuses(answered('flags', { stdout: flags }), 'flags');
	await refuses({ env: { CFLAGS: '-I/a\n' } }, 'flags');
	await refuses({ env: { LDFLAGS: '-L/a\r' } }, 'flags');
	await refuses({ env: { LDFLAGS: '-L/a\0' } }, 'flags');
	await refuses({ env: { CFLAGS: 7 } }, 'flags');
	const { started } = await prepare({
		...answered('flags', { stdout: '' }),
		env: { CFLAGS: ' -pthread\t-I/a ', LDFLAGS: '-L/b' }
	});
	const { args } = started.find((one) => stepOf(one) === 'witness');
	assert.deepEqual(args.slice(3), ['-pthread', '-I/a', '-L/b', '-ldl']);
});

linux('the library that is lent is the one that was tested', async () => {
	const inBuild = (step, name, act) => ({
		changes: { [step]: (_phase, { directory }) => void act(path.join(directory, name)) }
	});
	const text = (file) => fs.writeFileSync(file, 'text');
	const more = (file) => fs.appendFileSync(file, 'more');
	await refuses(inBuild('compile', 'build/cffi.so', text), 'compile');
	await refuses(inBuild('compile', 'build/tests/libtestlib.so', text), 'compile');
	await refuses(inBuild('witness', 'native-entry-witness', text), 'witness');
	for (const name of ['build/cffi.so', 'build/tests/libtestlib.so'])
		await refuses(inBuild('feature', name, more), 'feature');
	for (const name of ['build/cffi.so', 'build/tests/libtestlib.so', 'native-entry-witness'])
		await refuses(inBuild('ffi', name, more), 'ffi');
	for (const [step, stdout] of [
		['entries', SAME],
		['ffi', GENUINE]
	]) {
		await refuses(answered(step, { stdout: `${stdout}more` }), step);
		await refuses(answered(step, { stdout, stderr: 'x' }), step);
	}
	await assert.rejects(prepare(inBuild('entries', 'build/ffi.so', text)), /^Error: EEXIST/);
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

test('two names are one library when they are one file, twice linked', () => {
	const { sameProvider } = provider;
	const fact = (change) => ({
		dev: 1n,
		ino: 2n,
		nlink: 2n,
		isFile: () => true,
		isSymbolicLink: () => false,
		...change
	});
	const sha = '1'.repeat(64);
	assert.equal(sameProvider(fact(), fact({ nlink: 3n }), sha, sha), undefined);
	const odd = [
		undefined,
		...[{ dev: 1 }, { ino: 2 }, { nlink: 2 }, { nlink: 1n }, { dev: 3n }, { ino: 3n }].map(fact),
		fact({ isFile: () => false }),
		fact({ isSymbolicLink: () => true })
	];
	for (const one of odd) {
		assert.throws(() => sameProvider(one, fact(), sha, sha), { message: REFUSED });
		assert.throws(() => sameProvider(fact(), one, sha, sha), { message: REFUSED });
	}
	for (const [first, second] of [
		[sha, '2'.repeat(64)],
		[undefined, undefined],
		['', ''],
		[`${sha}1`, `${sha}1`],
		[`x${sha}`, `x${sha}`]
	])
		assert.throws(() => sameProvider(fact(), fact(), first, second), { message: REFUSED });
});

test('only the pinned recipe is bound, at its one place', async () => {
	const { bindMeson } = provider;
	await pinnedRecipe(() => assert.equal(bindMeson(Buffer.from(RECIPE)), BOUND));
	assert.throws(() => bindMeson(Buffer.from(RECIPE)), { message: REFUSED });
	const { createHash } = crypto;
	crypto.createHash = () => {
		const double = { update: () => double, digest: () => PINNED.before };
		return double;
	};
	try {
		for (const text of ['', TARGET + TARGET])
			assert.throws(() => bindMeson(Buffer.from(text)), { message: REFUSED });
	} finally {
		crypto.createHash = createHash;
	}
});
