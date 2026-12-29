// tools/test/mutation/tools/maintainer-live/session-commands.test.js

/**
 * ==============================================================================
 * MODULE: Live Session, Commands, Typing And Logs
 * DESCRIPTION:
 * The command file the driver reads and the answer it writes, the wait until it
 * is quiet, the typist, and what is read back from its logs and configuration.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import sessionWorldModule from './lib/session-world.cjs';

const { sessionWorld } = sessionWorldModule;
const inWorld = (body) => async () => {
	const world = sessionWorld();
	try {
		await body(world);
	} finally {
		world.dispose();
	}
};
const read = (session, name) => fs.readFileSync(path.join(session.live, name), 'utf8');
const answer = (session, id, text) =>
	fs.writeFileSync(path.join(session.live, `res-${id}.txt`), text);

/** Answers each command 40 ms after it was written. */
function answering(world, session, reply = () => 'ok\tdone\n') {
	world.ticks.push(() => {
		const file = path.join(session.live, 'cmd.txt');
		if (!fs.existsSync(file)) return;
		const [id, name, ...args] = read(session, 'cmd.txt').trimEnd().split('\t');
		fs.rmSync(file);
		const text = reply(name, args, id);
		if (text !== null) answer(session, id, text);
	});
}

test(
	'a command is written whole, numbered, and its detail returned',
	inWorld(async (world) => {
		const session = world.session();
		const seen = [];
		world.ticks.push(() => {
			seen.push(read(session, 'cmd.txt'));
			answer(session, session.nextId - 1, 'ok\ta\tb\r\n');
		});
		assert.equal(await session.run('click', ['x', 'y']), 'a\tb');
		assert.equal(await session.run('info'), 'a\tb');
		assert.deepEqual(seen, ['1\tclick\tx\ty\n', '2\tinfo\n']);
		assert.deepEqual(world.sleeps, [40, 40]);
		assert.equal(fs.existsSync(path.join(session.live, 'cmd.tmp1')), false);
	})
);

test(
	'a refused command and a silent one fail by name',
	inWorld(async (world) => {
		const session = world.session();
		answering(world, session, (name) => (name === 'bad' ? 'error\tno such row\tx\n' : null));
		await assert.rejects(session.run('bad'), { message: 'bad: no such row\tx' });
		await assert.rejects(session.run('mute', [], 100), {
			message: 'mute: no answer within 100 ms'
		});
		await assert.rejects(session.run('slow'), /no answer within 180000 ms/);
	})
);

test(
	'a reload ending the process answers null only when the command may reload',
	inWorld(async (world) => {
		const session = world.session();
		world.serve(session, 30);
		world.ticks.push(() => world.alive.delete(30));
		assert.equal(await session.run('click', [], 1000, { followReload: true }), null);
		assert.deepEqual(world.sleeps, [40]);
		await assert.rejects(session.run('click', [], 100), /no answer/);
		fs.rmSync(path.join(session.live, 'alive.txt'));
		await assert.rejects(session.run('click', [], 100, { followReload: true }), /no answer/);
		world.serve(session, 31);
		await assert.rejects(session.run('click', [], 100, { followReload: true }), /no answer/);
	})
);

test(
	'the typist runs hook-free on its script and a failure carries its output',
	inWorld((world) => {
		const session = world.session();
		session.type([
			['mode', 'event'],
			['key', 'a']
		]);
		const [call] = world.synced;
		assert.equal(call.file, 'C:\\ahk.exe');
		assert.equal(call.args[0], '/ErrorStdOut');
		assert.equal(call.args[1], repoPaths.abs('ergoptia.windows', 'tests', 'live', 'typist.ahk'));
		assert.equal(call.args[2], path.join(session.live, 'typist-1.txt'));
		assert.equal(read(session, 'typist-1.txt'), 'mode\tevent\nkey\ta\n');
		assert.deepEqual(call.options, { encoding: 'utf8', timeout: 120000, windowsHide: true });
		session.type([], 5);
		assert.equal(world.synced[1].options.timeout, 5);
		assert.equal(session.nextId, 3);
		world.sync = () => ({ status: 2, stdout: 'so ', stderr: 'se' });
		assert.throws(() => session.type([]), { message: 'the typist exited with 2: so se' });
	})
);

const logFile = (session, name, text) => {
	fs.mkdirSync(session.logs, { recursive: true });
	fs.writeFileSync(path.join(session.logs, name), text);
};

test(
	'logged errors and lines are read from the logs, the error copies skipped',
	inWorld((world) => {
		const session = world.session();
		assert.deepEqual(session.loggedErrors(), []);
		assert.deepEqual(session.logLines('x'), []);
		logFile(session, 'a.log', ' [ERROR] one \r\n[INFO] two needle\n [FATAL] three\n[WARN] ERROR\n');
		logFile(session, 'b.log', '[INFO] two needle\r\n');
		logFile(session, 'errors_a.log', '[ERROR] copy needle\n');
		logFile(session, 'c.txt', '[ERROR] not a log needle\n');
		assert.deepEqual(session.loggedErrors(), ['[ERROR] one', '[FATAL] three']);
		assert.deepEqual(session.logLines('needle'), ['[INFO] two needle']);
	})
);

test(
	'the configuration is read without its BOM, empty when absent',
	inWorld((world) => {
		const session = world.session();
		assert.equal(session.configText(), '');
		session.seed('autohotkey/config.toml', '﻿a = "﻿"');
		assert.equal(session.configText(), 'a = "﻿"');
	})
);

test(
	'the processes of a session are its AutoHotkey ones named after its wrapper',
	inWorld((world) => {
		const session = world.session();
		session.wrapper = path.join('d', 'w.ahk');
		world.table = () => '1\tautohotkey64.exe\tc\n2\tcmd.exe\tc\n';
		assert.deepEqual(
			session.processes().map((p) => p.pid),
			[1]
		);
		assert.ok(world.synced[0].args[2].includes("'*w.ahk*'"));
	})
);

/** A quiet driver serving `pid` that answers `info`. */
function quiet(world, pid = 50) {
	const session = world.session();
	world.serve(session, pid);
	session.wrapper = 'w.ahk';
	answering(world, session);
	return session;
}
const settle = 2500;

test(
	'a quiet driver that answers is reported as not reloaded after 2.5 s',
	inWorld(async (world) => {
		const session = quiet(world);
		assert.deepEqual(await session.quiesce(50), { pid: 50, reloaded: false });
		assert.equal(world.sleeps.filter((ms) => ms === 150).length, Math.ceil(settle / 150));
		assert.equal(session.reloading, false);
		assert.equal(session.nextId, 2);
	})
);

const calm = (world) => world.sleeps.filter((ms) => ms === 150).length;

test(
	'every change of the configuration, a log or the serving pid restarts the quiet time',
	inWorld(async (world) => {
		for (const change of [
			(session) => session.seed('autohotkey/config.toml', `n = ${world.elapsed}`),
			(session) => fs.appendFileSync(path.join(session.logs, 'a.log'), 'x'),
			(session) => fs.writeFileSync(path.join(session.logs, `${world.elapsed}.log`), '')
		]) {
			world.ticks.length = 0;
			world.sleeps.length = 0;
			world.elapsed = 0;
			const session = quiet(world);
			fs.mkdirSync(session.logs, { recursive: true });
			fs.writeFileSync(path.join(session.logs, 'a.log'), '');
			let steps = 0;
			world.ticks.push(() => {
				if (world.sleeps.at(-1) === 150 && ++steps === 10) change(session);
			});
			await session.quiesce(50, { quietMs: 3000 });
			assert.equal(calm(world), 10 + Math.ceil(3000 / 150));
		}
	})
);

test(
	'a new serving pid is followed and counted as a reload',
	inWorld(async (world) => {
		const session = quiet(world);
		world.ticks.push((ms) => ms === 300 && world.serve(session, 51));
		assert.deepEqual(await session.quiesce(50), { pid: 51, reloaded: true });
	})
);

test(
	'a dead driver is replaced by the next one that serves',
	inWorld(async (world) => {
		const session = quiet(world);
		world.ticks.push((ms) => {
			if (ms === 150) world.alive.delete(50);
			if (ms === 450) world.serve(session, 52);
		});
		session.child = { exitCode: 0 };
		assert.deepEqual(await session.quiesce(50), { pid: 52, reloaded: true });
		assert.ok(world.elapsed >= 450 + settle, `${world.elapsed}`);
	})
);

test(
	'a serving pid that is dead or zero is not adopted',
	inWorld(async (world) => {
		for (const text of ['99\n', '0\n']) {
			const session = quiet(world);
			world.alive.add(0);
			fs.writeFileSync(path.join(session.live, 'alive.txt'), text);
			assert.deepEqual(await session.quiesce(50), { pid: 50, reloaded: false });
			world.ticks.length = 0;
		}
		const session = quiet(world);
		fs.rmSync(path.join(session.live, 'alive.txt'));
		assert.deepEqual(await session.quiesce(50), { pid: 50, reloaded: false });
	})
);

test(
	'two processes of the session mean a reload is under way',
	inWorld(async (world) => {
		const session = quiet(world);
		const two = '1\tAutoHotkey.exe\tw\n2\tAutoHotkey.exe\tw\n';
		let listed = 0;
		world.table = () => (++listed === 1 ? two : '1\tAutoHotkey.exe\tw\n');
		await session.quiesce(50);
		assert.equal(calm(world), 2 * Math.ceil(settle / 150));
	})
);

test(
	'a command failing while the process lives is an error; a dying one is retried',
	inWorld(async (world) => {
		const session = world.session();
		world.serve(session, 60);
		answering(world, session, () => 'error\tstuck\n');
		await assert.rejects(session.quiesce(60), /info: stuck/);
		assert.equal(session.reloading, false);
		world.ticks.length = 0;
		let asked = 0;
		answering(world, session, () => {
			if (++asked > 1) return 'ok\n';
			world.alive.delete(60);
			world.ticks.push(() => !world.alive.has(61) && world.serve(session, 61));
			return 'error\tgone\n';
		});
		assert.deepEqual(await session.quiesce(60), { pid: 61, reloaded: true });
	})
);

test(
	'a change made while the command was answered restarts the quiet time',
	inWorld(async (world) => {
		const session = world.session();
		world.serve(session, 70);
		let asked = 0;
		answering(world, session, () => {
			if (++asked === 1) session.seed('autohotkey/config.toml', 'late = 1');
			return 'ok\n';
		});
		await session.quiesce(70);
		assert.equal(asked, 2);
		assert.equal(calm(world), 2 * Math.ceil(settle / 150));
	})
);

test(
	'a driver that never settles is reported after the limit',
	inWorld(async (world) => {
		const session = quiet(world);
		await assert.rejects(session.quiesce(50, { quietMs: 900, maxMs: 600 }), {
			message: 'the driver was still busy after 600 ms'
		});
		assert.equal(calm(world), 4);
		assert.equal(session.reloading, false);
	})
);

test(
	'the command asked at the end of the quiet time has at least 5 s to answer',
	inWorld(async (world) => {
		const session = world.session();
		world.serve(session, 80);
		answering(world, session, () => null);
		await assert.rejects(session.quiesce(80, { quietMs: 0, maxMs: 1000 }), /within 5000 ms/);
		world.ticks.length = 0;
		answering(world, session, () => null);
		await assert.rejects(session.quiesce(80, { quietMs: 150, maxMs: 20000 }), /within 19850 ms/);
	})
);
