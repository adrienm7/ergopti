// tools/test/mutation/tools/maintainer-live/lib/session-world.cjs

/**
 * ==============================================================================
 * MODULE: Fake Driver Processes
 * DESCRIPTION:
 * Loads the live session over a fake clock, fake child processes and a fake
 * process table, on a temporary folder: no AutoHotkey or PowerShell starts.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { EventEmitter } = require('node:events');
const { load } = require('../../lib/load.cjs');

/** The `child_process` of a session world, noting what is started. */
function fakeChildProcess(world) {
	return {
		spawn: (file, args, options) => {
			const child = new EventEmitter();
			child.stdout = new EventEmitter();
			child.stderr = new EventEmitter();
			child.exitCode = null;
			child.killed = 0;
			child.kill = () => {
				child.killed += 1;
			};
			world.spawned.push({ file, args, options, child });
			world.child = child;
			world.onSpawn?.(child);
			return child;
		},
		spawnSync: (file, args, options) => {
			world.synced.push({ file, args, options });
			const answer = world.sync(file, args, options);
			if (answer !== undefined) return answer;
			return { status: 0, stdout: file === 'powershell.exe' ? world.table() : '', stderr: '' };
		}
	};
}

/** The startup code fixture of a session world. */
function fakeFixture(world) {
	return {
		STARTUP_SCRATCH_REMOVAL: { recursive: true, force: true, maxRetries: 3 },
		createStartupCodeFixture: (target, source) => {
			const windows = path.join(target, 'windows');
			fs.mkdirSync(windows, { recursive: true });
			const made = { windows, source, target, closed: 0 };
			made.close = () => {
				made.closed += 1;
			};
			world.fixtures.push(made);
			return made;
		},
		prepareStartupPersonalInclude: (windows, config) => {
			world.included = { windows, config };
		}
	};
}

/**
 * Builds a session world.
 * @returns {object} `session(name, overlay)` makes a LiveSession; `alive` is the
 *   set of live pids; `table` what the process listing answers; `ticks` runs
 *   after each sleep with the elapsed ms.
 */
function sessionWorld() {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'live-session-'));
	const world = {
		scratch,
		elapsed: 0,
		sleeps: [],
		alive: new Set(),
		table: () => '',
		ticks: [],
		spawned: [],
		synced: [],
		sync: () => undefined,
		fixtures: []
	};
	const childProcess = fakeChildProcess(world);
	const fixture = fakeFixture(world);
	world.process = {
		pid: 4242,
		env: { KEPT: '1' },
		kill: (pid, signal) => {
			if (signal !== 0 || !world.alive.has(pid)) throw new Error('ESRCH');
			return true;
		}
	};
	const globals = {
		Date: { now: () => 500000 + world.elapsed },
		setTimeout: (resolve, ms) => {
			world.elapsed += ms;
			world.sleeps.push(ms);
			if (world.elapsed > 3600000) throw new Error('the session never stopped waiting');
			for (const tick of world.ticks) tick(world.elapsed);
			queueMicrotask(resolve);
		}
	};
	world.module = load('maintainer/windows-live-checks-session.cjs', {
		stubs: { child_process: childProcess, '../test/lib/ahk-startup-fixture.cjs': fixture },
		process: world.process,
		globals
	}).exports;
	world.session = (name = 'one', overlay) =>
		new world.module.LiveSession('C:\\ahk.exe', scratch, name, overlay);
	/** Says which pid serves, and keeps it alive. */
	world.serve = (session, pid) => {
		world.alive.add(pid);
		fs.writeFileSync(path.join(session.live, 'alive.txt'), `${pid}\n`);
	};
	world.dispose = () => fs.rmSync(scratch, { recursive: true, force: true });
	return world;
}

module.exports = { sessionWorld };
