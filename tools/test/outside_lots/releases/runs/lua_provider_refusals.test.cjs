// tools/test/outside_lots/releases/runs/lua_provider_refusals.test.cjs

/**
 * ==============================================================================
 * MODULE: Lua 5.4 Modules Refusals Test
 * DESCRIPTION:
 * No other source, tool, flag or library than the pinned and tested ones is ever lent
 * to the proofs of the updater.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const { linked, program, repo } = require('../../support/native_run_world.cjs');
const {
	BOUND,
	COMMIT,
	GENUINE,
	PINNED,
	RECIPE,
	REFUSED,
	SAME,
	TARGET,
	TREE,
	linux,
	pinnedRecipe,
	prepare,
	provider,
	refuses,
	stepOf
} = require('../../support/lua_provider_world.cjs');

const answered = (step, answer) => ({ changes: { [step]: () => answer } });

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
			'meson.build\0code/ffi.cc',
			'meson.build\0meson.build\0',
			'../work\0',
			'code/../../x\0',
			'code/.git/config\0',
			'code\0'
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
						fs.appendFileSync(path.join(directory, 'source/code/ffi.cc'), 'more')
				}
			},
			step
		);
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

linux('a tool is searched where the system has it, past what is no program', async () => {
	const { started, tools } = await prepare({ system: true, env: { PATH: '' } });
	assert.equal(started[0].command, path.join(tools, 'git'));
	const place = {};
	const found = await prepare({
		env: {
			get PATH() {
				return place.path;
			}
		},
		before({ work, tools: real }) {
			const first = path.join(work, 'first');
			fs.mkdirSync(first);
			fs.writeFileSync(path.join(first, 'ninja'), 'text', { mode: 0o755 });
			place.path = `${first}:${real}`;
		}
	});
	const { env } = found.started.find((one) => stepOf(one) === 'setup');
	assert.equal(env.NINJA, path.join(found.tools, 'ninja'));
	// The compiler and the Lua of the caller are the programs, not links to them.
	for (const name of ['cc', 'lua5.4'])
		await refuses({ before: ({ tools: real }) => linked(path.join(real, name)) });
	await refuses({ env: { CXX: 'c++\n' }, before: ({ tools: real }) => program(real, 'c++\n') });
});

linux('a clone that ended badly leaves nothing to the next one', async () => {
	let left = 2;
	const seen = [];
	const { said } = await prepare({
		changes: {
			clone({ args }) {
				const rest = path.join(args.at(-1), 'rest');
				seen.push(fs.existsSync(rest));
				fs.writeFileSync(rest, '');
				left -= 1;
				// The last bad one had not even made its folder.
				if (left === 0) fs.rmSync(args.at(-1), { recursive: true });
				if (left >= 0) return { status: 1 };
				fs.rmSync(rest);
				return undefined;
			}
		}
	});
	assert.deepEqual([seen, said.length], [[false, false, false], 2]);
});

/** Puts a folder where a file is read. */
const folderAt = (file) => {
	fs.rmSync(file);
	fs.mkdirSync(file);
};

linux('a folder in place of a file is refused as anything that is no file', async () => {
	const recipe = ({ args }) => folderAt(path.join(args[1], 'meson.build'));
	await refuses({ changes: { 'ls-files': (phase) => void recipe(phase) } }, 'ls-files');
	const log = (_phase, { directory }) =>
		folderAt(path.join(directory, 'build/meson-logs/testlog.json'));
	await refuses({ changes: { test: (...given) => void log(...given) } }, 'feature');
	const options = {};
	const before = ({ work }) => {
		options.sourceRoot = path.join(work, 'sources');
		const witness = repo('{tools.test}/fixtures/lua54-provider-entry.c');
		fs.mkdirSync(path.join(options.sourceRoot, witness), { recursive: true });
	};
	await refuses({ options, before });
});

test('a test of another project is none of the tests asked for', () => {
	const rows = (between) =>
		provider.TEST_NAMES.map((name) => ({
			name: `cffi-lua${between}${name}`,
			result: 'OK',
			returncode: 0
		}));
	assert.equal(provider.vendorReceipt(rows(':'), true).passed, 23);
	assert.throws(() => provider.vendorReceipt(rows(' '), true), /vendor test name/);
});
