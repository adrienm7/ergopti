// tools/test/mutation/tools/test_runners/lua_coverage_command.test.js

/**
 * ==============================================================================
 * MODULE: The Coverage Of The Lua Suites, Its Command
 * DESCRIPTION:
 * What the measure starts and keeps, what the command says of it, and that a red
 * test, a worse file or a stale reason never ends a check with status 0.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const require = createRequire(import.meta.url);
const combine = require('../../../../coverage/lua/combine.cjs');
const ledger = require('../../../../coverage/lua/ledger.cjs');
const reasons = require('../../../../coverage/lua/reasons.cjs');
const lua = (name) => tool('coverage', 'lua', name);
const MACOS = repoPaths.rel('ergoptia.macos');
const LINUX = repoPaths.rel('ergoptia.linux');
const file = (lines, unrunLines = [], functions = 1, unrunFunctions = []) => ({
	lines,
	unrunLines,
	functions,
	unrunFunctions
});

/** Runs the command over a measure that found this. */
async function command(
	args,
	{ judged = {}, red = [], logs = [], admitted = {}, kept = {}, text = '' } = {}
) {
	const asked = [];
	const wrote = [];
	const errors = [];
	const process_ = fakeProcess({ argv: ['node', 'run.cjs', ...args] });
	const console_ = fakeConsole();
	console_.error = (error) => errors.push(error.message);
	load(lua('run.cjs'), {
		main: true,
		process: process_,
		console: console_,
		fakes: {
			fs: {
				...fs,
				readFileSync: (name, ...rest) =>
					String(name).startsWith(REPO + path.sep) && rest[0] === 'utf8'
						? text
						: fs.readFileSync(name, ...rest)
			},
			'./record.cjs': {
				record: async (options) => (asked.push(options), { ran: 'the rows', red, logs })
			},
			'./combine.cjs': { ...combine, combine: (ran) => (assert.equal(ran, 'the rows'), judged) },
			'./file-names.cjs': { writeByFile: (...given) => wrote.push(given) },
			'./ledger.cjs': { ...ledger, readLedger: () => admitted },
			'./reasons.cjs': { ...reasons, readReasons: () => kept },
			'./sources.cjs': { DRIVERS: ['macos', 'linux'] }
		}
	});
	await new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
	return { asked, wrote, errors, code: process_.exitCode, out: console_.out };
}

test('a measure tells its figure and is no check', async () => {
	const judged = { 'x/a.lua': file(8, [1, 2, 3, 7], 4, [1]), 'x/b.lua': file(2, [], 0) };
	const { asked, code, out } = await command([], { judged, red: ['macos t.lua'] });
	assert.equal(code, 0);
	assert.deepEqual(asked, [{ driver: undefined, files: undefined, jobs: undefined }]);
	assert.deepEqual(out, [
		'all: 60.00 % of 10 lines (4 unrun), 75.00 % of 4 functions (1 unrun), 2 files',
		'RED macos t.lua'
	]);
	const none = await command([]);
	assert.deepEqual(none.out, [
		'all: 100.00 % of 0 lines (0 unrun), 100.00 % of 0 functions (0 unrun), 0 files'
	]);
});

test('one file is told line by line', async () => {
	const judged = { 'x/a.lua': file(8, [1, 2, 3, 7, 9, 10], 4, [1, 5]), 'x/b.lua': file(2) };
	const { out } = await command(['--file=/a'], { judged });
	assert.deepEqual(out.slice(0, 3), [
		'x/a.lua: 25.00 % of 8 lines (6 unrun), 50.00 % of 4 functions (2 unrun), 1 files',
		'  lines: 1-3, 7, 9-10',
		'  functions: 1, 5'
	]);
	assert.equal(out.length, 4);
});

test('some tests of a driver are measured, and the files written', async (t) => {
	const folder = temporary(t);
	const at = (name) => path.join(folder, name);
	fs.writeFileSync(at('list'), 'a.lua\nb.lua\n');
	const judged = { 'x/a.lua': file(1) };
	const { asked } = await command(
		[
			'--driver=linux',
			`--tests=${at('list')}`,
			'--jobs=3',
			`--report=${at('report')}`,
			`--log=${at('log')}`
		],
		{ judged, logs: ['one', 'two'] }
	);
	assert.deepEqual(asked, [{ driver: 'linux', files: ['a.lua', 'b.lua'], jobs: 3 }]);
	assert.deepEqual(JSON.parse(fs.readFileSync(at('report'), 'utf8')), judged);
	assert.equal(fs.readFileSync(at('log'), 'utf8'), 'one\ntwo');
	await command([`--log=${at('single')}`], { logs: ['one'] });
	assert.equal(fs.readFileSync(at('single'), 'utf8'), 'one');
	await command([`--log=${at('empty')}`]);
	assert.ok(!fs.existsSync(at('empty')), 'a log of nothing is not written');
});

const REASON = { kind: 'machine', source: 'x()', reason: 'r' };
const MEASURED = { judged: { 'x/a.lua': file(3, [1, 3]) }, text: 'x()\ny()\nz()\n' };

test('a check is green when nothing got worse and each reason still holds', async () => {
	const { code, out } = await command(['--check'], {
		...MEASURED,
		admitted: { 'x/a.lua': { lines: 2, functions: 0 } },
		kept: { 'x/a.lua': [REASON] }
	});
	assert.equal(code, 0);
	assert.deepEqual(out.slice(1), [
		'2 unrun block(s): 0 kept though no input reaches them, 1 only a real machine runs, 0 a test runs from a copy, 1 without a reason.'
	]);
});

test('a check fails on one more unrun line, a stale reason or a red test', async () => {
	const good = { ...MEASURED, admitted: { 'x/a.lua': { lines: 2, functions: 0 } } };
	const worse = await command(['--check'], {
		...good,
		admitted: { 'x/a.lua': { lines: 1, functions: 0 } }
	});
	assert.equal(worse.code, 1);
	assert.equal(worse.out[1], 'WORSE x/a.lua: 2 lines no test runs, 1 admitted: 1, 3');
	const stale = await command(['--check'], {
		...good,
		kept: { 'x/a.lua': [{ ...REASON, source: 'gone()' }] }
	});
	assert.equal(stale.code, 1);
	assert.equal(stale.out.at(-1), 'STALE x/a.lua: "gone()" starts no block that no test runs.');
	assert.equal((await command(['--check'], { ...good, red: ['linux t.lua'] })).code, 1);
	const better = await command(['--check'], {
		...good,
		admitted: { 'x/a.lua': { lines: 3, functions: 1 } }
	});
	assert.equal(better.code, 0);
	const lower = (count) =>
		`${count} count(s) went down: npm run coverage:lua -- --shrink writes them.`;
	assert.equal(better.out[1], lower(2));
	const one = await command(['--check'], {
		...good,
		admitted: { 'x/a.lua': { lines: 3, functions: 0 } }
	});
	assert.equal(one.out[1], lower(1));
});

test('a shrink writes the lower counts', async () => {
	const { code, wrote } = await command(['--shrink'], {
		...MEASURED,
		admitted: { 'x/a.lua': { lines: 5, functions: 0 } }
	});
	assert.equal(code, 0);
	assert.deepEqual(wrote, [[ledger.LEDGER, { 'x/a.lua': { lines: 2, functions: 0 } }]]);
	assert.deepEqual((await command([], MEASURED)).wrote, []);
});

test('the command line is refused unless it is whole', async () => {
	for (const [args, said] of [
		[['--driver=windows'], '--driver is one of macos, linux'],
		[['--tests=x'], '--tests needs its --driver'],
		[['--check', '--driver=linux'], 'the ledger is read against both drivers and every test'],
		[['--shrink', '--driver=linux'], 'the ledger is read against both drivers and every test'],
		[['--file='], 'Invalid argument: --file='],
		[['--other=1'], 'Invalid argument: --other=1'],
		[['x--file=1'], 'Invalid argument: x--file=1'],
		[['check'], 'Invalid argument: check']
	]) {
		const { code, errors, asked } = await command(args);
		assert.deepEqual([code, errors, asked], [1, [said], []]);
	}
});

const HOOK = path.join(REPO, lua('line_hook.lua'));
const CHECKS = ['word-context', 'word-engine-host', 'js-0046'];

/** Loads the recorder on a host whose suites, compiler and programs the test plays. */
function recorder({
	cc = { status: 0 },
	tracked = {},
	shards = () => [],
	inventory = CHECKS,
	ends = () => ({})
} = {}) {
	const built = [];
	const suites = [];
	const programs = [];
	let running = 0;
	let most = 0;
	const console_ = fakeConsole();
	const { exports } = load(lua('record.cjs'), {
		console: console_,
		process: fakeProcess({ env: { KEPT: '1' } }),
		fakes: {
			fs,
			child_process: {
				spawnSync: (...given) => (built.push(given), cc),
				spawn(command_, args, options) {
					const child = new EventEmitter();
					child.stdout = new EventEmitter();
					child.stderr = new EventEmitter();
					programs.push({ command: command_, args, options });
					running += 1;
					most = Math.max(most, running);
					setImmediate(() => {
						running -= 1;
						const { error, status = 0, output = [] } = ends(command_, args);
						if (error) return child.emit('error', error);
						for (const [stream, text] of output) child[stream].emit('data', Buffer.from(text));
						return child.emit('close', status);
					});
					return child;
				}
			},
			'../../lib/drivers/driver-files.cjs': {
				trackedUnder: ([prefix]) => (tracked[prefix] || []).map((name) => prefix + name)
			},
			'../../test/lib/job-slots.cjs': { hostJobs: () => 2 },
			'../../test/lib/js-feature-inventory.cjs': {
				loadInventory: (root) => (
					assert.equal(root, REPO),
					{
						checks: ['other', ...inventory].map((id) => ({
							id,
							name: `check ${id}`,
							cmd: 'node',
							args: [id]
						}))
					}
				)
			},
			'../../test/lib/lua-shards.cjs': {
				luaRuntime: (driver) => ({ command: { macos: 'lua', linux: 'luajit' }[driver] }),
				async runLuaShards(options) {
					suites.push(options);
					const folder = options.host.env.ERGOPTI_LUA_COVERAGE;
					fs.writeFileSync(
						path.join(folder, options.driver),
						`${{ macos: 'lua', linux: 'luajit' }[options.driver]}\t${options.driverRoot}\nmain.lua\t1,2\t0\n`
					);
					for (const one of shards(options)) options.onShard(one);
				}
			}
		}
	});
	return { ...exports, built, suites, programs, most: () => most, console: console_ };
}

test('each interpreter has its own hook, and a host that cannot build it says why', () => {
	const { buildHooks, built } = recorder();
	buildHooks('/to');
	const source = path.join(REPO, lua('line_hook.c'));
	const flags = ['-O2', '-shared', '-fPIC', '-Wl,-z,nodelete'];
	assert.deepEqual(built, [
		[
			'cc',
			[...flags, '-DHOOK_LUA54', '-o', path.join('/to', 'lua54.so'), source],
			{ encoding: 'utf8' }
		],
		['cc', [...flags, '-o', path.join('/to', 'luajit.so'), source], { encoding: 'utf8' }]
	]);
	assert.ok(fs.existsSync(source));
	assert.throws(() => recorder({ cc: { error: new Error('ENOENT') } }).buildHooks('/to'), {
		message: 'the C compiler could not start: ENOENT'
	});
	assert.throws(() => recorder({ cc: { status: 1, stderr: 'why' } }).buildHooks('/to'), {
		message: 'the lua54 hook does not build: why'
	});
});

test('the hook is named to every Lua process below', () => {
	assert.deepEqual(recorder().hookEnvironment('/rows', '/build'), {
		...{ KEPT: '1', ERGOPTI_LUA_COVERAGE: '/rows', ERGOPTI_LUA_COVERAGE_BUILD: '/build' },
		...{ ERGOPTI_LUA_COVERAGE_HOOK: HOOK, LUA_INIT: `@${HOOK}` }
	});
	assert.ok(fs.existsSync(HOOK));
});

test('every test of a driver is measured but the one about the compiler', () => {
	const names = [
		'tests/unit/test_b.lua',
		'tests/unit/core/lifecycle/test_boot_trace_cache.lua',
		'tests/unit/test_a.lua',
		'main.lua'
	];
	const { testFiles } = recorder({ tracked: { [`${LINUX}/`]: names } });
	assert.deepEqual(testFiles('linux'), ['tests/unit/test_a.lua', 'tests/unit/test_b.lua']);
});

test('what each process ran is joined by file, those of the repository alone', (t) => {
	const { readRows } = recorder();
	const rows = temporary(t);
	const root = path.join(rows, 'root');
	fs.mkdirSync(root);
	const put = (name, text) => fs.writeFileSync(path.join(rows, name), text);
	put('one', `lua\t${root}/deep\n../a.lua\t1,2\t0\nb.lua\t\t7\n/elsewhere/c.lua\t1\t1\n`);
	put('two', `lua\t${root}\na.lua\t2,30\t\n`);
	put('three', `luajit\t${root}\na.lua\t9\t5\n`);
	fs.renameSync(root, `${rows}-root`);
	t.after(() => fs.rmSync(`${rows}-root`, { recursive: true }));
	const ran = readRows(rows, root);
	const plain = (map) =>
		Object.fromEntries(
			[...map].map(([name, { lines, functions }]) => [name, [[...lines], [...functions]]])
		);
	assert.deepEqual(plain(ran.macos), { 'a.lua': [[1, 2, 30], [0]], 'deep/b.lua': [[], [7]] });
	assert.deepEqual(plain(ran.linux), { 'a.lua': [[9], [5]] });
});

test('a whole measure runs both suites, both corpora and the checks that run Lua', async () => {
	const shard = (files, red = []) => ({ files, red, output: `log of ${files}` });
	const world = recorder({
		tracked: {
			[`${MACOS}/`]: ['tests/unit/test_a.lua', 'tests/unit/test_b.lua'],
			[`${LINUX}/`]: ['tests/unit/test_c.lua']
		},
		shards: ({ driver, files }) =>
			driver === 'macos' ? [shard([files[0]]), shard([files[1]], [files[1]])] : [shard(files)],
		ends: (command_, args) =>
			args[0] === 'js-0046'
				? {
						status: 3,
						output: [
							['stdout', 'out '],
							['stderr', 'err']
						]
					}
				: {}
	});
	const { ran, red, logs } = await world.record();
	const [macos, linux] = world.suites;
	const { host, onShard, ...asked } = macos;
	assert.deepEqual(asked, {
		driver: 'macos',
		driverRoot: path.join(REPO, MACOS),
		files: ['tests/unit/test_a.lua', 'tests/unit/test_b.lua'],
		jobs: 2
	});
	assert.deepEqual([host.wrap, host.limitSeconds, host.env.LUA_INIT], [[], 900, `@${HOOK}`]);
	assert.equal(linux.driver, 'linux');
	assert.deepEqual(
		world.programs.map(({ command: name, args, options }) => [name, args, options.cwd]),
		[
			['lua', ['tests/e2e/run_e2e.lua'], path.join(REPO, MACOS)],
			['luajit', ['tests/e2e/run_e2e.lua'], path.join(REPO, LINUX)],
			...CHECKS.map((id) => ['node', [id], REPO])
		]
	);
	assert.ok(
		world.programs.every(
			({ options }) => options.env === host.env && options.stdio.join() === 'ignore,pipe,pipe'
		)
	);
	assert.equal(world.most(), 2);
	assert.deepEqual(red, ['macos tests/unit/test_b.lua', 'check js-0046']);
	assert.deepEqual(logs, ['log of tests/unit/test_b.lua', 'out err']);
	assert.deepEqual([...ran.macos.keys()], [`${MACOS}/main.lua`]);
	assert.deepEqual(world.console.out.slice(0, 3), [
		'[macos] 1/2 files, 0 red',
		'[macos] 2/2 files, 1 red',
		'[linux] 1/1 files, 1 red'
	]);
	assert.ok(
		world.console.out.includes('[ok] macos tests/e2e/run_e2e.lua') &&
			world.console.out.includes('[red] check js-0046')
	);
	assert.equal(world.built.length, 2, 'both hooks are built first');
	assert.match(path.basename(host.env.ERGOPTI_LUA_COVERAGE), /^ergopti-lua-coverage-/);
	assert.match(path.basename(host.env.ERGOPTI_LUA_COVERAGE_BUILD), /^ergopti-lua-hooks-/);
	assert.ok(
		!fs.existsSync(host.env.ERGOPTI_LUA_COVERAGE) &&
			!fs.existsSync(host.env.ERGOPTI_LUA_COVERAGE_BUILD)
	);
});

test('chosen tests of one driver run alone', async () => {
	const world = recorder();
	await world.record({ driver: 'linux', files: ['a.lua'], jobs: 1 });
	assert.deepEqual(
		[world.suites.map(({ driver, files, jobs }) => [driver, files, jobs]), world.programs],
		[[['linux', ['a.lua'], 1]], []]
	);
	const all = recorder();
	await all.record({ driver: 'macos' });
	assert.deepEqual(
		all.programs.map(({ command: name }) => name),
		['lua', 'node', 'node', 'node']
	);
});

test('a check that left the suites, or a program that cannot start, stops the measure', async () => {
	await assert.rejects(recorder({ inventory: ['word-context'] }).record(), {
		message: 'no suite holds the check word-engine-host, js-0046'
	});
	await assert.rejects(recorder({ inventory: CHECKS.slice(1) }).record(), {
		message: 'no suite holds the check word-context'
	});
	await assert.rejects(
		recorder({ ends: () => ({ error: new Error('ENOENT lua') }) }).record(),
		/ENOENT lua/
	);
});

const names = require('../../../../coverage/lua/file-names.cjs');

test('a kept file names its places and gives them back', (t) => {
	const kept = path.join(temporary(t), 'kept.json');
	const files = {
		[`${MACOS}/b.lua`]: { lines: 1 },
		[`${LINUX}/a.lua`]: { lines: 2 },
		[`${repoPaths.rel('packages')}/z.lua`]: { lines: 3 }
	};
	names.writeByFile(kept, files);
	assert.equal(
		fs.readFileSync(kept, 'utf8'),
		`${JSON.stringify({ files: { '{ergoptia.linux}/a.lua': { lines: 2 }, '{ergoptia.macos}/b.lua': { lines: 1 }, '{packages}/z.lua': { lines: 3 } } }, null, '\t')}\n`
	);
	assert.deepEqual(names.readByFile(kept), files);
	assert.throws(() => names.writeByFile(kept, { 'elsewhere/a.lua': {} }), {
		message: 'elsewhere/a.lua is in no folder that holds shipped Lua code'
	});
	assert.throws(() => names.writeByFile(kept, { [`${MACOS}x/a.lua`]: {} }), /is in no folder/);
});
