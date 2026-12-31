// tools/test/mutation/tools/maintainer-live/session-start.test.js

/**
 * ==============================================================================
 * MODULE: Live Session, Starting And Stopping
 * DESCRIPTION:
 * The private driver is booted from a copy, in its own profile, and every
 * process it started is stopped; the machine's own driver is left alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import appDirs from '../../../lib/app-dirs.cjs';
import products from '../../../../lib/product/identifiers.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import sessionWorldModule from './lib/session-world.cjs';

const { sessionWorld } = sessionWorldModule;
const { app } = products;

/** Runs `body` with a world of its own. */
const inWorld = (body) => async () => {
	const world = sessionWorld();
	try {
		await body(world);
	} finally {
		world.dispose();
	}
};

/** A session that serves as soon as it is spawned. */
function served(world, name, overlay, pid = 77) {
	const session = world.session(name, overlay);
	world.onSpawn = () => world.serve(session, pid);
	return session;
}

test(
	'a session keeps everything under its own folder',
	inWorld((world) => {
		const session = world.session('a');
		assert.equal(session.root, path.join(world.scratch, 'a'));
		assert.ok(fs.existsSync(path.join(world.scratch, 'a', 'live')));
		assert.equal(session.config, path.join(world.scratch, 'a', 'config'));
		assert.equal(
			session.logs,
			path.join(session.root, ...appDirs.segments('logs.windows', 'windows'))
		);
		session.seed('autohotkey/config.toml', 'x = 1\n');
		assert.equal(
			fs.readFileSync(path.join(session.config, 'autohotkey', 'config.toml'), 'utf8'),
			'x = 1\n'
		);
		session.stageStartupClicks([['A', 'B'], ['C']]);
		assert.equal(
			fs.readFileSync(path.join(session.live, 'shell.txt'), 'utf8'),
			'click\tA\tB\nclick\tC\n'
		);
		assert.deepEqual(session.startupClickReport(), []);
		fs.writeFileSync(path.join(session.live, 'shell-result.txt'), 'clicked\tx\r\n\nfailed\ty\n');
		assert.deepEqual(session.startupClickReport(), ['clicked\tx', 'failed\ty']);
	})
);

test(
	'the driver is started from a copy, with its live commands before its own code',
	inWorld(async (world) => {
		const session = served(world, 'boot', {
			'sub.ahk': 'old content',
			'new.ahk': null
		});
		fs.mkdirSync(path.join(session.root, 'code', 'windows'), { recursive: true });
		fs.writeFileSync(path.join(session.root, 'code', 'windows', 'new.ahk'), 'new');
		assert.equal(await session.start(), 77);
		const [made] = world.fixtures;
		assert.equal(made.target, path.join(session.root, 'code'));
		assert.equal(made.source, repoPaths.abs('ergoptia.windows'));
		assert.equal(fs.readFileSync(path.join(made.windows, 'sub.ahk'), 'utf8'), 'old content');
		assert.equal(fs.existsSync(path.join(made.windows, 'new.ahk')), false);
		const wrapper = path.join(made.windows, '.ergopti_live_4242_boot.ahk');
		const text = fs.readFileSync(wrapper, 'utf8');
		const [head] = text.split('\n');
		assert.equal(head, '﻿#Requires AutoHotkey v2.0+');
		const live = (file) =>
			fs
				.readFileSync(repoPaths.abs('ergoptia.windows', 'tests', 'live', file), 'utf8')
				.replace(/^﻿/, '');
		assert.equal(
			text,
			'﻿#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := LiveServe\n' +
				'_DriverStartupSmokeInspectShell := LiveShellHook\n' +
				`${live('live_harness.ahk')}\n${live('live_checks.ahk')}\n${live('live_browsers.ahk')}\n#Include ${app.ahk}\n`
		);
		assert.deepEqual(world.included, { windows: made.windows, config: session.config });
		const [spawned] = world.spawned;
		assert.equal(spawned.file, 'C:\\ahk.exe');
		assert.deepEqual(spawned.args, ['/ErrorStdOut', wrapper]);
		assert.equal(spawned.options.cwd, made.windows);
		assert.deepEqual(spawned.options.stdio, ['ignore', 'pipe', 'pipe']);
		assert.equal(spawned.options.windowsHide, false);
		const { env } = spawned.options;
		assert.equal(env.KEPT, '1');
		assert.equal(env.LOCALAPPDATA, session.root);
		assert.equal(env.ERGOPTI_STARTUP_SMOKE_DIR, session.root);
		assert.match(env.ERGOPTI_STARTUP_SMOKE_NONCE, /^[0-9a-f]{32}$/);
		assert.equal(env.ERGOPTI_STARTUP_SMOKE_LIVE_INPUT, '1');
		spawned.child.stdout.emit('data', 'out ');
		spawned.child.stderr.emit('data', 'err');
		assert.equal(session.output, 'out err');
		assert.equal(session.reloading, false);
		await session.start();
		assert.equal(world.fixtures.length, 1, 'the copy is made once');
		session.release();
		session.release();
		assert.equal(made.closed, 1);
		assert.equal(session.code, null);
	})
);

const row = (pid, name, command) => `${pid}\t${name}\t${command}`;

test(
	'beside another driver the session boots without real input, and extra env wins',
	inWorld(async (world) => {
		world.table = () => row(9, 'AutoHotkey64.exe', `C:\\x\\${app.ahk}`) + '\r\n';
		const session = served(world, 'beside');
		await session.start({ env: { EXTRA: 'yes' } });
		const { env } = world.spawned[0].options;
		assert.equal(env.ERGOPTI_STARTUP_SMOKE_LIVE_INPUT, '');
		assert.equal(env.EXTRA, 'yes');
	})
);

test(
	'only other drivers count: scripts and executables of the application, ours excluded',
	inWorld((world) => {
		const exe = `${app.name}.exe`;
		world.table = () =>
			[
				row(1, 'AutoHotkey64.exe', `"a.exe" "C:\\d\\${app.ahk.toUpperCase()}"`),
				row(2, exe, `C:\\Programs\\${exe}`),
				row(3, 'notepad.exe', `notepad C:\\d\\${app.ahk}`),
				row(4, 'AutoHotkey.exe', 'AutoHotkey other.ahk'),
				row(5, 'AutoHotkey.exe', `AutoHotkey ${world.scratch}/s/${app.ahk}`),
				row(6, 'MyAutoHotkey.exe', `x ${app.ahk}`),
				''
			].join('\r\n');
		assert.deepEqual(world.module.otherDriverPids(world.scratch), [1, 2]);
	})
);

test(
	'the process listing asks PowerShell for the marker, quotes doubled, tabs kept',
	inWorld((world) => {
		world.table = () => '12\tn.exe\ta\tb\r\n\r\n';
		assert.deepEqual(world.module.processesMatching("it's"), [
			{ pid: 12, name: 'n.exe', command: 'a\tb' }
		]);
		const [call] = world.synced;
		assert.equal(call.file, 'powershell.exe');
		assert.deepEqual(call.args.slice(0, 2), ['-NoProfile', '-Command']);
		assert.ok(call.args[2].includes("-like '*it''s*' }"), call.args[2]);
		assert.match(call.args[2], /^Get-CimInstance Win32_Process \| Where-Object/);
		assert.match(call.args[2], /"\$\(\$_\.ProcessId\)`t\$\(\$_\.Name\)`t\$\(\$_\.CommandLine\)"/);
		assert.deepEqual(call.options, { encoding: 'utf8', windowsHide: true });
	})
);

test(
	'waiting for the driver follows a new pid and ignores a dead or old one',
	inWorld(async (world) => {
		const session = world.session('wait');
		fs.writeFileSync(path.join(session.live, 'alive.txt'), '0\n');
		world.alive.add(0);
		world.ticks.push((ms) => {
			if (ms === 100) fs.writeFileSync(path.join(session.live, 'alive.txt'), '5\n');
			if (ms === 200) world.alive.add(5);
			if (ms === 300) world.serve(session, 6);
		});
		assert.equal(await session.awaitServing(5, 1000), 6);
		assert.deepEqual(world.sleeps, [100, 100, 100]);
	})
);

test(
	'a driver that never serves is reported with the end of its output',
	inWorld(async (world) => {
		const session = world.session('dead');
		session.output = `head${'x'.repeat(1996)}tail`;
		await assert.rejects(session.awaitServing(0, 300), {
			message: `no driver served within 300 ms:\n${'x'.repeat(1996)}tail`
		});
		assert.deepEqual(world.sleeps, [100, 100, 100]);
		session.child = { exitCode: 3 };
		await assert.rejects(session.awaitServing(0, 300), {
			message: `the driver exited with 3 before serving:\n${'x'.repeat(1996)}tail`
		});
		session.reloading = true;
		await assert.rejects(session.awaitServing(0, 100), /no driver served/);
	})
);

test(
	'a boot that expects a reload lets the first process exit',
	inWorld(async (world) => {
		const session = world.session('reload');
		world.onSpawn = (child) => {
			child.exitCode = 0;
			world.ticks.push((ms) => ms === 100 && world.serve(session, 8));
		};
		assert.equal(await session.start({ expectReload: true }), 8);
		assert.equal(session.reloading, false);
		fs.rmSync(path.join(session.live, 'alive.txt'));
		world.ticks.length = 0;
		await assert.rejects(session.start(), /exited with 0 before serving/);
		assert.ok(world.sleeps.length < 5);
	})
);

test(
	'the boot waits two minutes and no more',
	inWorld(async (world) => {
		const session = world.session('slow');
		await assert.rejects(session.start(), /no driver served within 120000 ms/);
	})
);

const wrapped = (session) => {
	session.wrapper = path.join(session.root, '.ergopti_live_1_x.ahk');
	return session;
};

test(
	'stopping asks the driver to stop and leaves nothing to kill when it does',
	inWorld(async (world) => {
		const session = wrapped(world.session('stop'));
		let listed = 0;
		world.table = () => (listed++ < 2 ? row(3, 'AutoHotkey.exe', 'w') : '');
		session.child = { exitCode: null, killed: 0, kill: () => (session.child.killed += 1) };
		await session.stop();
		assert.equal(fs.readFileSync(path.join(session.live, 'stop.txt'), 'utf8'), 'stop\n');
		assert.deepEqual(world.sleeps, [200, 200]);
		assert.equal(world.synced.filter((call) => call.file === 'taskkill.exe').length, 0);
		assert.equal(session.child.killed, 1);
	})
);

test(
	'a process still there after 8 s is killed with its children, only AutoHotkey ones',
	inWorld(async (world) => {
		const session = wrapped(world.session('kill'));
		world.table = () => [row(3, 'AutoHotkey64.exe', 'w'), row(4, 'powershell.exe', 'w')].join('\n');
		session.child = { exitCode: 0, kill: () => assert.fail('it had exited') };
		await session.stop();
		assert.equal(world.sleeps.length, 40);
		const kills = world.synced.filter((call) => call.file === 'taskkill.exe');
		assert.deepEqual(
			kills.map((call) => [call.args, call.options]),
			[[['/PID', '3', '/T', '/F'], { windowsHide: true }]]
		);
		assert.ok(world.synced[0].args[2].includes('.ergopti_live_1_x.ahk'));
	})
);

test(
	'a session never started stops without listing or killing anything',
	inWorld(async (world) => {
		const session = world.session('never');
		fs.rmSync(session.root, { recursive: true });
		await session.stop();
		assert.deepEqual(world.synced, []);
		assert.deepEqual(world.sleeps, []);
	})
);

test(
	'a restart clears the channel and the receipt, keeps the profile and counts from 1',
	inWorld(async (world) => {
		const session = served(world, 'again');
		await session.start();
		world.table = () => '';
		session.seed('keep.toml', 'k');
		fs.writeFileSync(path.join(session.live, 'res-1.txt'), 'ok');
		fs.writeFileSync(path.join(session.root, 'ready.json'), '{}');
		session.nextId = 9;
		assert.equal(await session.restart({ startupClicks: [['Z']] }), 77);
		assert.equal(fs.existsSync(path.join(session.live, 'res-1.txt')), false);
		assert.equal(fs.existsSync(path.join(session.live, 'stop.txt')), false);
		assert.equal(fs.existsSync(path.join(session.root, 'ready.json')), false);
		assert.equal(fs.readFileSync(path.join(session.config, 'keep.toml'), 'utf8'), 'k');
		assert.equal(fs.readFileSync(path.join(session.live, 'shell.txt'), 'utf8'), 'click\tZ\n');
		assert.equal(session.nextId, 1);
		assert.equal(world.spawned.length, 2);
		assert.equal(world.spawned[0].child.killed, 1);
		await session.restart();
		assert.equal(fs.existsSync(path.join(session.live, 'shell.txt')), false);
	})
);

test(
	'the scratch folder is removed whole',
	inWorld((world) => {
		const folder = path.join(world.scratch, 'x', 'y');
		fs.mkdirSync(folder, { recursive: true });
		world.module.removeScratch(path.join(world.scratch, 'x'));
		world.module.removeScratch(path.join(world.scratch, 'absent'));
		assert.equal(fs.existsSync(path.join(world.scratch, 'x')), false);
	})
);
