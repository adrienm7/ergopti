// tools/test/mutation/tools/maintainer-live/session-limits.test.js

/**
 * ==============================================================================
 * MODULE: Live Session, Edges
 * DESCRIPTION:
 * A driver under a former name, the lowest process ids, the exact limits of the
 * waits and the changes that must restart the quiet time.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import products from '../../../../lib/product/products.cjs';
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
const alive = (session) => path.join(session.live, 'alive.txt');

/** Answers each command at the sleep after it was written. */
function answering(world, session) {
	world.ticks.push(() => {
		const file = path.join(session.live, 'cmd.txt');
		if (!fs.existsSync(file)) return;
		const [id] = fs.readFileSync(file, 'utf8').split('\t');
		fs.rmSync(file);
		fs.writeFileSync(path.join(session.live, `res-${id.trim()}.txt`), 'ok\n');
	});
}

/** A session with a configuration and a log, its driver serving `pid`. */
function settled(world, pid = 50) {
	const session = world.session();
	world.serve(session, pid);
	session.wrapper = 'w.ahk';
	session.seed('autohotkey/config.toml', 'a');
	fs.mkdirSync(session.logs, { recursive: true });
	fs.writeFileSync(path.join(session.logs, 'a.log'), 'x');
	answering(world, session);
	return session;
}
const calm = (world) => world.sleeps.filter((ms) => ms === 150).length;
/** Runs `change` at the tenth quiet step. */
function atTenth(world, change) {
	let steps = 0;
	world.ticks.push(() => {
		if (world.sleeps.at(-1) === 150 && ++steps === 10) change();
	});
}

test(
	'a driver still named as the application was before counts as another one',
	inWorld((world) => {
		const rows = products
			.formerFolders()
			.map((former, i) => `${i + 1}\t${former.file_stem}.exe\tC:\\x\\${former.file_stem}.exe`);
		world.table = () => rows.join('\n');
		assert.ok(rows.length > 0);
		assert.deepEqual(
			world.module.otherDriverPids(world.scratch),
			rows.map((row, i) => i + 1)
		);
		assert.ok(world.synced[0].args[2].includes("-like '**'"));
	})
);

test(
	'the lowest process id is a serving driver like any other',
	inWorld(async (world) => {
		const session = world.session();
		world.serve(session, 1);
		assert.equal(await session.awaitServing(0, 300), 1);
		world.onSpawn = () => world.serve(session, 1);
		assert.equal(await session.start(), 1);
		world.ticks.push(() => world.alive.delete(1));
		assert.equal(await session.run('click', [], 1000, { followReload: true }), null);
	})
);

test(
	'the lowest process id is followed during a reload',
	inWorld(async (world) => {
		const session = settled(world);
		world.ticks.push((ms) => ms === 300 && world.serve(session, 1));
		assert.deepEqual(await session.quiesce(50), { pid: 1, reloaded: true });
	})
);

test(
	'a configuration rewritten in place restarts the quiet time',
	inWorld(async (world) => {
		const session = settled(world);
		atTenth(world, () => session.seed('autohotkey/config.toml', 'longer'));
		await session.quiesce(50);
		assert.equal(calm(world), 27);
	})
);

test(
	'a change of the serving file alone restarts the quiet time',
	inWorld(async (world) => {
		const session = settled(world);
		atTenth(world, () => fs.writeFileSync(alive(session), '999\n'));
		assert.deepEqual(await session.quiesce(50), { pid: 50, reloaded: false });
		assert.equal(calm(world), 27);
	})
);

test(
	'a log size and a serving id that only read alike when run together are changes',
	inWorld(async (world) => {
		const session = settled(world);
		const log = path.join(session.logs, 'a.log');
		fs.writeFileSync(alive(session), '23\n');
		atTenth(world, () => {
			fs.writeFileSync(log, 'x'.repeat(12));
			fs.writeFileSync(alive(session), '3\n');
		});
		await session.quiesce(50);
		assert.equal(calm(world), 27);
	})
);

test(
	'a dead driver with no successor is reported, however quiet the logs',
	inWorld(async (world) => {
		const session = settled(world);
		world.ticks.length = 0;
		world.alive.delete(50);
		session.output = 'out';
		await assert.rejects(session.quiesce(50, { quietMs: 150, maxMs: 1000 }), {
			message: 'no driver served within 120000 ms:\nout'
		});
	})
);

test(
	'exactly 2.5 s without a change is quiet enough',
	inWorld(async (world) => {
		const session = settled(world);
		let jumped = false;
		world.ticks.unshift(() => {
			if (!jumped) world.elapsed = 2500;
			jumped = true;
		});
		await session.quiesce(50);
		assert.equal(calm(world), 1);
	})
);

test(
	'the default limit of the quiet wait is two minutes',
	inWorld(async (world) => {
		const session = settled(world);
		let size = 1;
		world.ticks.push(() => {
			fs.writeFileSync(path.join(session.logs, 'a.log'), 'x'.repeat((size += 1)));
			world.elapsed = Math.max(world.elapsed, 120000);
		});
		await assert.rejects(session.quiesce(50), {
			message: 'the driver was still busy after 120000 ms'
		});
		assert.equal(calm(world), 1);
	})
);

test(
	'an answer arriving as the limit passes is too late',
	inWorld(async (world) => {
		const session = world.session();
		world.ticks.push(
			(ms) => ms === 80 && fs.writeFileSync(path.join(session.live, 'res-1.txt'), 'ok\n')
		);
		await assert.rejects(session.run('info', [], 80), /no answer within 80 ms/);
	})
);

test(
	'an answer file that cannot be read yet is read again',
	inWorld(async (world) => {
		const session = world.session();
		const result = path.join(session.live, 'res-1.txt');
		fs.mkdirSync(result);
		world.ticks.push((ms) => {
			if (ms !== 80) return;
			fs.rmdirSync(result);
			fs.writeFileSync(result, 'ok\tread\n');
		});
		assert.equal(await session.run('info'), 'read');
	})
);
