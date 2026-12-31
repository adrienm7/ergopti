// tools/test/mutation/tools/test_runners/lua_shard_processes.test.js

/**
 * ==============================================================================
 * MODULE: The Processes Of The Lua Shard Runner
 * DESCRIPTION:
 * How lua-shards.cjs starts a runner on each host and judges the way it ended.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const SHARDS = tool('test', 'lib', 'lua-shards.cjs');

/** Loads the shard module on a host whose processes the test plays. */
function shards({ platform = 'linux', probe = {}, play, runtime = 'luajit', fakes = {} } = {}) {
	const calls = [];
	const spawned = [];
	const process_ = fakeProcess({ platform, env: { HOSTS: 'own' } });
	const { exports } = load(SHARDS, {
		process: process_,
		fakes: {
			fs,
			child_process: {
				spawnSync(...call) {
					calls.push(call);
					return typeof probe === 'function' ? probe(call) : { status: 0, stdout: '', ...probe };
				},
				spawn(command_, args, options) {
					const child = new EventEmitter();
					child.stdout = new EventEmitter();
					child.stderr = new EventEmitter();
					const at = (name) =>
						args
							.find((one) => one.startsWith(name))
							?.slice(name.length)
							.replace(/^\/wsl/, '');
					const call = {
						command: command_,
						args,
						options,
						files: at('--files='),
						red: at('--red-file=')
					};
					call.list = fs.readFileSync(call.files, 'utf8');
					spawned.push(call);
					setImmediate(() => play(child, call));
					return child;
				}
			},
			...fakes,
			'../run-linux-lua.cjs': { findRuntime: () => runtime },
			'./unit-durations.cjs': { expectedSeconds: (_, name) => (name.includes('slow') ? 9 : 1) }
		}
	});
	return { ...exports, calls, spawned };
}
const green = (child, { red, list }) => {
	if (red) fs.writeFileSync(red, `modules ${list.split('\n').length - 1}\ncomplete\n`);
	child.emit('close', 0, null);
};

test('each POSIX host runs the suite with the interpreter of its driver', () => {
	assert.deepEqual(shards().luaRuntime('macos'), { command: 'lua', wsl: false });
	assert.deepEqual(shards().luaRuntime('linux'), { command: 'luajit', wsl: false });
	assert.deepEqual(shards({ runtime: 'lua5.4' }).luaRuntime('linux').command, 'lua5.4');
	assert.deepEqual(shards({ runtime: null }).luaRuntime('linux').command, 'luajit');
});

test('Windows runs both suites in WSL, or says why it cannot', () => {
	const ready = shards({ platform: 'win32' });
	assert.deepEqual(ready.luaRuntime('macos'), { command: 'lua5.4', wsl: true });
	assert.deepEqual(ready.luaRuntime('linux'), { command: 'luajit', wsl: true });
	assert.deepEqual(ready.calls[0], [
		'wsl.exe',
		['--exec', 'lua5.4', '-v'],
		{ encoding: 'utf8', timeout: 60000, windowsHide: true }
	]);
	const why = (probe) => shards({ platform: 'win32', probe }).luaRuntime('macos').skipped;
	const said = (reason) =>
		`WSL with lua5.4 is unavailable (${reason}); the macos tests of this change run in CI only`;
	assert.equal(why({ error: new Error('ENOENT'), status: 0 }), said('ENOENT'));
	assert.equal(why({ status: 1, stderr: ' no distribution \n' }), said('no distribution'));
	assert.equal(why({ status: 4, stderr: '' }), said('exit 4'));
});

/** Runs one list of files on a host. */
const runList = (world, files, more = {}) =>
	world.runLuaShards({ driver: 'linux', driverRoot: '/driver', lists: [files], jobs: 1, ...more });

test('a runner is given its files and its receipt, and both go away', async () => {
	const world = shards({ play: green });
	const seen = [];
	const { shards: ended } = await runList(world, ['tests/a.lua', 'tests/b.lua'], {
		onShard: (one) => seen.push(one)
	});
	const [{ command: program, args, options, list, files }] = world.spawned;
	assert.deepEqual(
		[program, args[0], args.length, list],
		['luajit', 'tests/run.lua', 3, 'tests/a.lua\ntests/b.lua\n']
	);
	assert.deepEqual(
		[options.cwd, options.env, options.stdio, options.windowsHide],
		[
			'/driver',
			{ HOSTS: 'own', TMPDIR: path.join(path.dirname(files), 'tmp') },
			['ignore', 'pipe', 'pipe'],
			true
		]
	);
	assert.ok(!fs.existsSync(path.dirname(files)));
	assert.deepEqual(
		[ended[0].red, ended[0].names, ended[0].status, ended[0].signal, ended[0].output],
		[[], {}, 0, null, '']
	);
	assert.ok(ended[0].seconds >= 0 && ended[0].seconds < 30);
	assert.deepEqual(seen, ended);
});

test('a green end without its receipt is red, unless none was asked for', async () => {
	const silent = (status) => (child) => {
		child.stdout.emit('data', Buffer.from('out '));
		child.stderr.emit('data', Buffer.from('err'));
		child.emit('close', status, null);
	};
	const asked = await runList(shards({ play: silent(0) }), ['tests/a.lua']);
	assert.deepEqual([asked.shards[0].red, asked.shards[0].output], [['tests/a.lua'], 'out err']);
	assert.deepEqual(asked.shards[0].names, { 'tests/a.lua': ['(no test named)'] });
	const world = shards({ play: silent(0) });
	const old = await runList(world, ['tests/a.lua'], { receipt: false });
	assert.deepEqual([old.shards[0].red, world.spawned[0].args.length], [[], 2]);
	const failed = await runList(shards({ play: silent(2) }), ['tests/a.lua'], { receipt: false });
	assert.deepEqual(failed.shards[0].red, ['tests/a.lua']);
});

test('a runner that cannot start leaves its files red with the reason', async () => {
	const play = (child, call) => {
		child.emit('error', new Error('ENOENT luajit'));
		green(child, call);
	};
	const { shards: ended } = await runList(shards({ play }), ['tests/a.lua']);
	assert.deepEqual([ended[0].status, ended[0].red], [null, ['tests/a.lua']]);
	assert.match(ended[0].output, /^\nError: ENOENT luajit\n {4}at /);
});

test('the red of each file is named from the log', async () => {
	const play = (child, { red }) => {
		fs.writeFileSync(red, 'modules 2\nred tests.b\ncomplete\n');
		child.stdout.emit('data', Buffer.from('  FAIL tests.b — at 0x12aF\n'));
		child.emit('close', 1, null);
	};
	const { shards: ended } = await runList(shards({ play }), ['tests/a.lua', 'tests/b.lua']);
	assert.deepEqual([ended[0].red, ended[0].names], [['tests/b.lua'], { 'tests/b.lua': ['at 0x'] }]);
});

test('a stress run wraps, limits and seeds the runner', async () => {
	const hung = (child) => child.emit('close', 124, null);
	const host = { env: { X: '1' }, wrap: ['nice', '-n1'], limitSeconds: 5 };
	const world = shards({ play: hung });
	const { shards: ended } = await runList(world, ['tests/a.lua'], { host, shuffle: 0 });
	const [{ command: program, args, options }] = world.spawned;
	assert.deepEqual(
		[program, ...args.slice(0, 6)],
		['nice', '-n1', 'timeout', '--kill-after=30', '5', 'luajit', 'tests/run.lua']
	);
	assert.equal(args.at(-1), '--shuffle=0');
	assert.deepEqual(options.env, { X: '1' });
	assert.equal(ended[0].output, '\nThe shard hung: stopped after 5 s.\n');
	const other = shards({ play: hung });
	const { shards: free } = await runList(other, ['tests/a.lua'], { host: { env: {}, wrap: [] } });
	assert.deepEqual([other.spawned[0].command, free[0].output], ['luajit', '']);
	const { shards: failed } = await runList(
		shards({ play: (child) => child.emit('close', 1, null) }),
		['tests/a.lua'],
		{ host }
	);
	assert.equal(failed[0].output, '', 'another end is not a hang');
});

test('in WSL the runner gets the paths and the PATH of Linux', async () => {
	const probe = ([, args]) => ({
		status: 0,
		stdout: args[1] === 'wslpath' ? `/wsl${args[3]}\n` : ''
	});
	const world = shards({ platform: 'win32', probe, play: green });
	const { shards: ended } = await runList(world, ['tests/a.lua']);
	const [{ command: program, args }] = world.spawned;
	assert.deepEqual(
		[program, ...args.slice(0, 7)],
		[
			'wsl.exe',
			'--cd',
			'/driver',
			'--exec',
			'env',
			'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin',
			'luajit',
			'tests/run.lua'
		]
	);
	assert.match(args[7], /^--files=\/wsl\/.*\/files\.txt$/);
	assert.match(args[8], /^--red-file=\/wsl\/.*\/red\.txt$/);
	assert.deepEqual(ended[0].red, []);
	for (const answer of [{ status: 1 }, { status: 0, error: new Error('x') }]) {
		const broken = shards({
			platform: 'win32',
			probe: ([, given]) => (given[1] === 'wslpath' ? answer : { status: 0 })
		});
		await assert.rejects(
			runList(broken, ['tests/a.lua']),
			/^Error: wslpath could not translate \//
		);
	}
	const absent = shards({ platform: 'win32', probe: { status: 1, stderr: 'x' } });
	assert.match((await runList(absent, ['tests/a.lua'])).skipped, /^WSL with luajit/);
});

test('shards hold ten seconds of tests, in the order of the suite', async () => {
	const { planShards } = shards();
	const plan = (files) => planShards('macos', files).map((one) => [one.files, one.seconds]);
	assert.deepEqual(plan(['a.lua', 'slow.lua', 'b.lua', 'slow2.lua']), [
		[['a.lua', 'slow.lua'], 10],
		[['b.lua', 'slow2.lua'], 10]
	]);
	assert.deepEqual(plan(['slow.lua', 'slow2.lua']).length, 2);
	assert.deepEqual(plan([]), []);
	const world = shards({ play: green });
	const run = await world.runLuaShards({
		driver: 'macos',
		driverRoot: '/d',
		files: ['b.lua', 'a.lua'],
		jobs: 1
	});
	assert.deepEqual(run.shards[0].files, ['a.lua', 'b.lua']);
	assert.deepEqual([world.spawned[0].command, world.spawned.length], ['lua', 1]);
});

test('the longest list starts first and each keeps its place', async () => {
	const world = shards({ play: green });
	const { shards: ended } = await world.runLuaShards({
		...{ driver: 'linux', driverRoot: '/d', jobs: 1 },
		lists: [['a.lua'], ['slow.lua', 'b.lua']]
	});
	assert.deepEqual(
		world.spawned.map(({ list }) => list),
		['slow.lua\nb.lua\n', 'a.lua\n']
	);
	assert.deepEqual(
		ended.map(({ files }) => files[0]),
		['a.lua', 'slow.lua']
	);
});

test('the Linux order follows the manifest and the lists it joins', (t) => {
	const root = temporary(t);
	const put = (name, text) => {
		fs.mkdirSync(path.join(root, 'tests'), { recursive: true });
		fs.writeFileSync(path.join(root, 'tests', name), text);
	};
	const { linuxManifest, suiteOrder } = shards();
	put(
		'test_manifest.lua',
		'local MODULES = {\n\t"tests.unit.m",\n\t"tests.unit.a",\n\t-- "tests.no",\n}\nfor _, l in ipairs({ require("tests.more"), MODULES }) do end\n'
	);
	put('more.lua', 'return {\n  "tests.unit.z",\n}\n');
	assert.deepEqual(linuxManifest(root), ['tests.unit.z', 'tests.unit.m', 'tests.unit.a']);
	const files = ['tests/unit/a.lua', 'tests/unit/new.lua', 'tests/unit/m.lua', 'tests/unit/z.lua'];
	assert.deepEqual(
		suiteOrder('linux', root, files),
		['z', 'm', 'a', 'new'].map((name) => `tests/unit/${name}.lua`)
	);
});

test('a path is translated by WSL itself, and joined as Linux joins it', async () => {
	const probe = ([, args]) => ({
		status: 0,
		stdout: args[1] === 'wslpath' ? `/wsl${args[3]}\n` : ''
	});
	const windowsJoin = (first, ...rest) =>
		first.startsWith('/wsl') ? [first, ...rest].join('\\') : path.join(first, ...rest);
	const world = shards({
		...{ platform: 'win32', probe, play: green },
		fakes: { path: { ...path, join: windowsJoin } }
	});
	await runList(world, ['tests/a.lua']);
	const folder = path.dirname(world.spawned[0].files);
	assert.ok(path.basename(folder).startsWith('ergopti-lua-shard-'));
	assert.deepEqual(world.calls.at(-1), [
		'wsl.exe',
		['--exec', 'wslpath', '-u', folder],
		{ encoding: 'utf8', timeout: 60000, windowsHide: true }
	]);
	assert.ok(world.spawned[0].args.at(-1).endsWith(`/wsl${folder}/red.txt`));
});

test('each list is queued with its own seconds, and told how long it took', async (t) => {
	let now = 0;
	t.mock.method(Date, 'now', () => (now += 3e6));
	const queued = [];
	const runPool = async (units, jobs) => {
		queued.push([jobs, units.map(({ seconds }) => seconds)]);
		return Promise.all(units.map((unit) => unit.run()));
	};
	const world = shards({ play: green, fakes: { './job-slots.cjs': { runPool } } });
	const { shards: ended } = await world.runLuaShards({
		...{ driver: 'linux', driverRoot: '/d', jobs: 3 },
		lists: [['a.lua'], ['slow.lua', 'b.lua']]
	});
	assert.deepEqual(queued, [[3, [1, 10]]]);
	assert.ok(ended.every(({ seconds }) => seconds % 3000 === 0 && seconds > 0));
});
