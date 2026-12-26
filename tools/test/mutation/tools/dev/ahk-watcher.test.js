// tools/test/mutation/tools/dev/ahk-watcher.test.js

/**
 * ==============================================================================
 * MODULE: Private AHK Watcher Tests
 * DESCRIPTION:
 * The watcher and its pm2 installer with a fake host: exact commands, delays,
 * messages and exit codes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import {
	REPO,
	load,
	tool,
	exitCode,
	fakeFs,
	fakeProcess,
	fakeConsole
} from '../lib/load-source.js';

const ROOTED = (...parts) => path.join(REPO, ...parts);
const OVERRIDE = repoPaths.abs('ergoptia.windows', '.local_ahk_path');

/** Loads the watcher and returns what it registered. */
function watch(files, { fail } = {}) {
	const fs = fakeFs(files);
	const runs = [];
	const watched = [];
	const timers = [];
	const cleared = [];
	const console_ = fakeConsole();
	const code = exitCode(() =>
		load(tool('dev', 'ahk/watch-ahk.js'), {
			console: console_,
			process: fakeProcess({ execPath: '/n' }),
			globals: {
				setTimeout: (run, delay) => timers.push({ run, delay }),
				clearTimeout: (id) => cleared.push(id)
			},
			fakes: {
				fs: { ...fs, watchFile: (...args) => watched.push(args) },
				path,
				child_process: {
					execFileSync: (...call) => {
						runs.push(call);
						if (fail) throw new Error('x');
					}
				}
			}
		})
	);
	return { code, lines: console_.lines, runs, watched, timers, cleared };
}

test('the watcher refuses a missing override, an empty one or a dangling one', () => {
	const none = watch({});
	assert.equal(none.code, 1);
	assert.deepEqual(none.lines, [['error', '❌ No .local_ahk_path found — nothing to watch.']]);
	for (const [content, shown] of [
		[' \n', ''],
		['/gone\n', '/gone']
	]) {
		const run = watch({ [OVERRIDE]: content });
		assert.equal(run.code, 1);
		assert.deepEqual(run.lines, [['error', `❌ Private AHK file not found: ${shown}`]]);
		assert.equal(run.watched.length, 0);
	}
});

test('a save runs the sync then the removal, once, after 300 ms', () => {
	const run = watch({ [OVERRIDE]: '/p\n', '/p': '' });
	assert.deepEqual(run.lines, [
		['log', '👁  Watching: /p'],
		['log', '    Pipeline will run on every save.\n']
	]);
	assert.equal(run.watched.length, 1);
	const [file, options, listener] = run.watched[0];
	assert.equal(file, '/p');
	assert.deepEqual(options, { interval: 500 });
	listener({ mtimeMs: 1 }, { mtimeMs: 1 });
	assert.equal(run.timers.length, 0);
	listener({ mtimeMs: 2 }, { mtimeMs: 1 });
	listener({ mtimeMs: 3 }, { mtimeMs: 2 });
	assert.deepEqual(
		run.timers.map((t) => t.delay),
		[300, 300]
	);
	assert.deepEqual(run.cleared, [null, 1]);
	assert.equal(run.runs.length, 0);
	run.timers[1].run();
	const options_ = { cwd: REPO, stdio: 'inherit' };
	assert.deepEqual(run.runs, [
		['/n', [repoPaths.abs('tools', 'dev', 'ahk/sync-private-ahk.js')], options_],
		['/n', [repoPaths.abs('tools', 'dev', 'ahk/remove_ahk_personal_configuration.js')], options_]
	]);
	assert.deepEqual(run.lines.slice(2), [
		['log', '\n🔄 Change detected — running update pipeline…'],
		['log', '✅ Done.\n']
	]);
});

test('a failing step stops the pipeline and is reported', () => {
	const run = watch({ [OVERRIDE]: '/p', '/p': '' }, { fail: true });
	run.watched[0][2]({ mtimeMs: 2 }, { mtimeMs: 1 });
	run.timers[0].run();
	assert.equal(run.runs.length, 1);
	assert.deepEqual(run.lines.at(-1), ['error', '❌ Pipeline failed (see output above).\n']);
});

/** Loads the installer; `fails(command, args)` decides which calls throw. */
function install({ platform = 'linux', files, fails = () => false } = {}) {
	const fs = fakeFs(files || { [OVERRIDE]: '/p\n', '/p': '' });
	const calls = [];
	const console_ = fakeConsole();
	let error = null;
	let code = -1;
	try {
		code = exitCode(() =>
			load(tool('dev', 'ahk/install-ahk-watcher.js'), {
				console: console_,
				fakes: {
					fs,
					path,
					os: { platform: () => platform },
					child_process: {
						execFileSync: (command, args, options) => {
							calls.push([command, args, options]);
							if (fails(command, args)) throw new Error('x');
						}
					}
				}
			})
		);
	} catch (caught) {
		error = caught;
	}
	return { calls, code, error, lines: console_.lines };
}

const PM2 = ROOTED('node_modules', '.bin', 'pm2');
const LOG = ROOTED('logs', 'ahk-watcher.log');
const START = [
	'start',
	repoPaths.abs('tools', 'dev', 'ahk/watch-ahk.js'),
	'--name',
	'ergopti-ahk-watcher',
	'--interpreter',
	'node',
	'--cwd',
	REPO,
	'--output',
	LOG,
	'--error',
	LOG,
	'--time'
];
const DELETE = ['delete', 'ergopti-ahk-watcher'];
const DONE = [
	'\n✅ Watcher started as pm2 process "ergopti-ahk-watcher"',
	'   Watching: /p',
	'   Logs: logs/ahk-watcher.log',
	'\n   To survive reboots, run once in your terminal:',
	'     npx pm2 startup',
	'   Then execute the command it prints.'
];

test('the installer refuses a missing override, an empty one or a dangling one', () => {
	const none = install({ files: {} });
	assert.equal(none.code, 1);
	assert.deepEqual(none.lines, [['error', '❌ No .local_ahk_path found.']]);
	for (const [content, shown] of [
		[' ', ''],
		['/gone ', '/gone']
	]) {
		const run = install({ files: { [OVERRIDE]: content } });
		assert.equal(run.code, 1);
		assert.deepEqual(run.lines, [['error', `❌ Private AHK file not found: ${shown}`]]);
		assert.equal(run.calls.length, 0);
	}
});

test('the daemon is pinged, the watcher replaced and the list saved', () => {
	for (const [platform, binary] of [
		['linux', PM2],
		['win32', `${PM2}.cmd`]
	]) {
		const run = install({ platform });
		const shared = { cwd: REPO, stdio: 'inherit', shell: platform === 'win32' };
		assert.deepEqual(run.calls, [
			[binary, ['ping'], { ...shared, stdio: 'ignore' }],
			[binary, DELETE, shared],
			[binary, START, shared],
			[binary, ['save'], shared]
		]);
		assert.deepEqual(
			run.lines,
			DONE.map((l) => ['log', l])
		);
	}
});

const WARN = ['warn', '⚠️  pm2 local binary failed, trying fallbacks (npx.cmd / npx).'];

test('a broken local binary falls back to npx, silently for the ping only', () => {
	const run = install({ fails: (command) => command === PM2 });
	assert.deepEqual(run.calls.map((c) => [c[0], c[1][0], c[1][1]]).slice(0, 4), [
		[PM2, 'ping', undefined],
		['npx', 'pm2', 'ping'],
		[PM2, 'delete', 'ergopti-ahk-watcher'],
		['npx', 'pm2', 'delete']
	]);
	assert.deepEqual(run.calls[3][1], ['pm2', ...DELETE]);
	assert.equal(run.calls.length, 8);
	assert.deepEqual(run.lines.slice(0, 3), [WARN, WARN, WARN]);
	assert.equal(run.lines.length, 3 + DONE.length);
});

test('Windows tries npx.cmd before npx', () => {
	const run = install({
		platform: 'win32',
		fails: (command) => command !== 'npx'
	});
	assert.deepEqual(
		run.calls.slice(0, 3).map((c) => c[0]),
		[`${PM2}.cmd`, 'npx.cmd', 'npx']
	);
	assert.equal(run.error, null);
});

test('a ping or delete that no candidate can run is tolerated, a start is not', () => {
	const ping = install({ fails: (command, args) => args.includes('ping') });
	assert.equal(ping.error, null);
	assert.equal(ping.calls.length, 5);
	const all = install({ fails: () => true });
	assert.equal(all.error.message, 'pm2 invocation failed (all fallbacks exhausted)');
	assert.equal(all.calls.length, 6);
	assert.deepEqual(all.lines, [WARN, WARN]);
});
