// tools/test/mutation/tools/coverage-lua/record.test.js

/**
 * ==============================================================================
 * MODULE: Lua Coverage Recorder Tests
 * DESCRIPTION:
 * Runs coverage/lua/record.cjs with a stand-in for the compiler, the suites and the
 * programs, which write rows as the real hook does: which tests are asked, what is
 * told of a red one, and that nothing stays on the disk.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, load, tool } from '../lib/load-source.js';

const require = createRequire(import.meta.url);
const shards = require('../../../lib/lua-shards.cjs');
const LINUX = repoPaths.rel('ergoptia.linux');
const MACOS = repoPaths.rel('ergoptia.macos');
const END_TO_END = 'tests/e2e/run_e2e.lua';
const IDS = ['word-context', 'word-engine-host', 'js-0046'];
const CHECKS = IDS.map((id) => ({ id, name: `check ${id}`, cmd: 'node', args: [id] }));
const TRACKED = [
	`${LINUX}/tests/unit/test_b.lua`,
	`${LINUX}/tests/unit/test_a.lua`,
	`${LINUX}/tests/unit/core/lifecycle/test_boot_trace_cache.lua`,
	`${LINUX}/lib/no_test.lua`,
	`${MACOS}/tests/unit/test_mac.lua`
];

/** Loads the recorder on an invented host. */
function recorder(world = {}) {
	const seen = { built: [], shards: [], programs: [], folders: new Set() };
	const childProcess = {
		spawnSync(command, args) {
			seen.built.push([command, path.basename(args[args.indexOf('-o') + 1])]);
			return world.compiler || { status: 0, stderr: '' };
		},
		spawn(command, args, { cwd, env }) {
			const child = Object.assign(new EventEmitter(), {
				stdout: new EventEmitter(),
				stderr: new EventEmitter()
			});
			seen.programs.push([command, ...args, path.relative(REPO, cwd)]);
			setImmediate(() => {
				if (world.cannotStart) return child.emit('error', new Error(world.cannotStart));
				child.stdout.emit('data', Buffer.from('said '));
				child.stderr.emit('data', Buffer.from(args[0]));
				seen.folders.add(env.ERGOPTI_LUA_COVERAGE).add(env.ERGOPTI_LUA_COVERAGE_BUILD);
				child.emit('close', args[0] === world.red ? 3 : 0);
			});
			return child;
		}
	};
	const { exports, console: console_ } = load(tool('coverage', 'lua', 'record.cjs'), {
		fakes: {
			fs,
			child_process: childProcess,
			'../../lib/drivers/driver-files.cjs': {
				trackedUnder: ([prefix]) => TRACKED.filter((file) => file.startsWith(prefix))
			},
			'../../test/lib/js-feature-inventory.cjs': {
				loadInventory: () => ({ checks: world.checks || [...CHECKS, { id: 'other' }] })
			},
			'../../test/lib/lua-shards.cjs': {
				...shards,
				async runLuaShards({ driver, driverRoot, files, jobs, host, onShard }) {
					seen.shards.push({ driver, files, jobs });
					const { command } = shards.luaRuntime(driver);
					fs.writeFileSync(
						path.join(host.env.ERGOPTI_LUA_COVERAGE, driver),
						`${command}\t${driverRoot}\nlib/x.lua\t1,2\t0\n/outside.lua\t1\t0\nlib/x.lua\t4\t\n`
					);
					for (const file of files)
						onShard({
							files: [file],
							red: file === world.red ? [file] : [],
							output: `log ${file}`
						});
				}
			}
		}
	});
	return { ...exports, seen, console: console_ };
}

test('asks every test of both drivers, the corpora and the checks', async () => {
	const { record, seen } = recorder();
	const { ran, red, logs } = await record({ jobs: 2 });
	assert.deepEqual(seen.built, [
		['cc', 'lua54.so'],
		['cc', 'luajit.so']
	]);
	assert.deepEqual(seen.shards, [
		{ driver: 'macos', files: ['tests/unit/test_mac.lua'], jobs: 2 },
		// The test of the compiler is left out: the hook turns the compiler off.
		{ driver: 'linux', files: ['tests/unit/test_a.lua', 'tests/unit/test_b.lua'], jobs: 2 }
	]);
	assert.deepEqual(
		new Set(seen.programs.map((program) => program.join(' '))),
		new Set([
			`${shards.luaRuntime('macos').command} ${END_TO_END} ${MACOS}`,
			`${shards.luaRuntime('linux').command} ${END_TO_END} ${LINUX}`,
			...IDS.map((id) => `node ${id} `)
		])
	);
	assert.deepEqual([red, logs], [[], []]);
	const row = { lines: new Set([1, 2, 4]), functions: new Set([0]) };
	assert.deepEqual(ran, {
		macos: new Map([[`${MACOS}/lib/x.lua`, row]]),
		linux: new Map([[`${LINUX}/lib/x.lua`, row]])
	});
	assert.equal(seen.folders.size, 2);
	for (const folder of seen.folders) assert.equal(fs.existsSync(folder), false);
});

test('runs the named tests of one driver and nothing else', async () => {
	const { record, seen } = recorder();
	const { ran } = await record({ driver: 'linux', files: ['one.lua'], jobs: 1 });
	assert.deepEqual(seen.shards, [{ driver: 'linux', files: ['one.lua'], jobs: 1 }]);
	assert.deepEqual(seen.programs, []);
	assert.equal(ran.macos.size, 0);
});

test('names a red test with its driver and keeps what it said', async () => {
	const { record, console: console_ } = recorder({ red: 'tests/unit/test_a.lua' });
	const { red, logs } = await record({ driver: 'linux', jobs: 1 });
	assert.deepEqual([red, logs], [['linux tests/unit/test_a.lua'], ['log tests/unit/test_a.lua']]);
	assert.ok(console_.out.includes('[linux] 2/2 files, 1 red'));
});

test('names a red program and keeps what it said on both outputs', async () => {
	const { record, console: console_ } = recorder({ red: END_TO_END });
	const { red, logs } = await record({ driver: 'linux', jobs: 1 });
	assert.deepEqual([red, logs], [[`linux ${END_TO_END}`], [`said ${END_TO_END}`]]);
	assert.ok(console_.out.includes(`[red] linux ${END_TO_END}`));
	assert.ok(console_.out.includes('[ok] check js-0046'));
});

for (const [name, world, reason] of [
	['a compiler that is absent', { compiler: { error: new Error('ENOENT') } }, /could not start/],
	['a hook that does not build', { compiler: { status: 1, stderr: 'bad' } }, /lua54 hook .*: bad/],
	['a check no suite holds', { checks: CHECKS.slice(1) }, /no suite holds the check word-context/],
	['a program that cannot start', { cannotStart: 'no lua' }, /no lua/]
])
	test(`fails on ${name}`, async () => {
		await assert.rejects(recorder(world).record({ driver: 'linux', jobs: 1 }), reason);
	});
