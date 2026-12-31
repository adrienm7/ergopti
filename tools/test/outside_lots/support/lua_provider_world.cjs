// tools/test/outside_lots/support/lua_provider_world.cjs

/**
 * ==============================================================================
 * MODULE: World Of The Lua 5.4 Modules Run
 * DESCRIPTION:
 * A small source that stands for the pinned one, and what each program of its build
 * answers when it passed: a case changes one of them and sees nothing lent.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { ROOT, movedPlaces, program } = require('./native_run_world.cjs');

const PROVIDER = require.resolve('../../prepare-linux-lua54-native-provider.cjs');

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
			fs.mkdirSync(path.join(source, 'code'), { recursive: true });
			fs.writeFileSync(path.join(source, 'meson.build'), RECIPE);
			fs.writeFileSync(path.join(source, 'code/ffi.cc'), 'code');
		},
		checkout: () => {},
		head: () => ({ stdout: `${COMMIT}\n` }),
		tree: () => ({ stdout: `${TREE}\n` }),
		status: () => {},
		'ls-files': () => ({ stdout: 'meson.build\0code/ffi.cc\0' }),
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
		name === '/usr/bin/python3' || (given.system && name.startsWith('/usr/bin/'))
			? path.join(tools, path.basename(name))
			: name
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

module.exports = {
	BOUND,
	COMMIT,
	GENUINE,
	NO_UNION,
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
	stepOf,
	vendorLog
};
