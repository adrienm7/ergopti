// tools/test/mutation/tools/maintainer-live/lib/world.cjs

/**
 * ==============================================================================
 * MODULE: Fake Windows For The Live Checks
 * DESCRIPTION:
 * Loads the live-check modules with a scripted driver session, a fake clock, a
 * fake home folder and fake child processes, so a check runs on any host and
 * starts nothing. Every command sent to the driver is written to a journal.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { load } = require('../../lib/load.cjs');

// Written out: the mutation run selects the tests that name the file they judge.
const MODULES = {
	config: 'maintainer/windows-live-checks-config.cjs',
	steps: 'maintainer/windows-live-checks-steps.cjs',
	typing: 'maintainer/windows-live-checks-typing.cjs',
	tray: 'maintainer/windows-live-checks-tray.cjs',
	use: 'maintainer/windows-live-checks-use.cjs',
	browsers: 'maintainer/windows-live-checks-browsers.cjs',
	list: 'maintainer/windows-live-checks-list.cjs'
};
const DEFAULT_TIMEOUT = 180000;

/** Compact JSON of a journal argument. */
const show = (value) => (value === undefined ? '' : ` ${JSON.stringify(value)}`);

/**
 * A driver session that answers from a script instead of running AutoHotkey.
 * `script.run[command]` is a value, a list consumed one call at a time, or a
 * function (args, session); the other fields replace what the driver shows.
 */
class FakeSession {
	constructor(world, name, script) {
		this.world = world;
		this.name = name;
		this.script = script;
		this.root = path.join(world.scratch, name);
		this.live = path.join(this.root, 'live');
		this.config = path.join(this.root, 'config');
		this.code = { windows: path.join(this.root, 'code') };
		this.child = { exitCode: null };
		this.logs = [...(script.logs || [])];
		this.errors = script.errors || [];
		fs.mkdirSync(this.live, { recursive: true });
		fs.mkdirSync(path.join(this.config, 'autohotkey'), { recursive: true });
		for (const [file, text] of Object.entries(script.rootFiles || {}))
			fs.writeFileSync(path.join(this.root, file), text);
	}

	note(text) {
		this.world.note(`${this.name}: ${text}`);
	}

	/** Writes a file of the configuration folder, as the driver would. */
	write(relative, text) {
		const file = path.join(this.config, relative);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}

	/** Removes a file of the configuration folder. */
	remove(relative) {
		fs.rmSync(path.join(this.config, relative), { force: true });
	}

	read(relative) {
		const file = path.join(this.config, relative);
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : '';
	}

	configText() {
		return this.read('autohotkey/config.toml');
	}

	seed(relative, text) {
		this.note(`seed ${relative}${show(text)}`);
		this.write(relative, text);
		this.script.seeded?.(relative, this);
	}

	/** What the driver writes in its configuration folder while it boots. */
	boot() {
		for (const [file, text] of Object.entries(this.script.files || {})) this.write(file, text);
	}

	async start(options) {
		this.note(`start${show(options)}`);
		this.boot();
		return this.script.start ? this.script.start(this) : 100;
	}

	async restart(options) {
		this.note(`restart${show(options)}`);
		this.boot();
		return this.script.restart ? this.script.restart(this) : 200;
	}

	async stop() {
		this.note('stop');
	}

	async run(command, args, timeout = DEFAULT_TIMEOUT, options) {
		const extra = (timeout === DEFAULT_TIMEOUT ? '' : ` t=${timeout}`) + show(options);
		this.note(`run ${command}${show(args)}${extra}`);
		// The driver pumps its own messages for that long: the check's clock moves on.
		if (command === 'pump') this.world.tick(Number(args[0]));
		let answer = this.script.run?.[command];
		if (Array.isArray(answer)) {
			if (answer.length === 0) throw new Error(`no more scripted answers for ${command}`);
			answer = answer.shift();
		}
		if (typeof answer === 'function') answer = await answer(args || [], this);
		if (answer instanceof Error) throw answer;
		return answer === undefined ? '' : answer;
	}

	async quiesce(pid, options) {
		this.note(`quiesce ${pid}${show(options)}`);
		let answer = this.script.quiesce;
		if (Array.isArray(answer)) answer = answer.shift();
		if (typeof answer === 'function') answer = await answer(pid, this);
		return answer || { pid, reloaded: false };
	}

	type(lines) {
		this.note(`type${show(lines)}`);
		this.lines = lines;
		this.script.type?.(lines, this);
	}

	logLines(fragment) {
		return this.logs.filter((line) => line.includes(fragment));
	}

	loggedErrors() {
		return typeof this.errors === 'function' ? this.errors(this) : this.errors;
	}

	processes() {
		const count = this.script.drivers;
		return Array(typeof count === 'function' ? count(this) : (count ?? 1)).fill({});
	}

	startupClickReport() {
		return this.script.clickReport || [];
	}
}

/** The journal with a run of one identical line written once with its count. */
function compact(lines) {
	const out = [];
	for (const line of lines) {
		const last = out[out.length - 1];
		if (last && last.line === line) last.count += 1;
		else out.push({ line, count: 1 });
	}
	return out.map(({ line, count }) => (count === 1 ? line : `${line} x${count}`));
}

/**
 * Builds a world.
 * @param {object} [options] `script(name)` gives a session's script (or one
 *   script object for all); `skip` is the other-driver reason; `pids` the other
 *   drivers; `spawn(file, args, options)` answers child processes;
 *   `processes(marker)` lists processes.
 * @returns {object} The world, with its loaded modules and `run(id)`.
 */
function makeWorld(options = {}) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'live-fake-'));
	const home = path.join(scratch, 'home');
	fs.mkdirSync(path.join(home, 'Downloads'), { recursive: true });
	const world = { scratch, home, journal: [], spawned: [], sessions: [], clock: { t: 1000000 } };
	world.note = (line) =>
		world.journal.push(
			line
				.split(JSON.stringify(scratch).slice(1, -1))
				.join('<scratch>')
				.split(scratch)
				.join('<scratch>')
		);
	// A check that loops on the clock and never stops fails instead of hanging.
	world.tick = (ms) => {
		world.clock.t += ms;
		if (world.clock.t - 1000000 > 3600000) throw new Error('the check never stopped waiting');
	};
	const childProcess = {
		spawnSync: (file, args, opts) => {
			world.spawned.push({ file, args, options: opts });
			world.note(`spawn ${file}`);
			return options.spawn?.(file, args, opts, world) || { status: 0, stdout: '', stderr: '' };
		}
	};
	const live = {
		WINDOWS: options.windows || path.join(scratch, 'windows'),
		sleep: async (ms) => {
			world.tick(ms);
			world.note(`sleep ${ms}`);
			options.onSleep?.(world);
		},
		processesMatching: (marker) => {
			world.note(`processes ${marker}`);
			return options.processes?.(marker, world) || [];
		}
	};
	const stubs = {
		child_process: childProcess,
		os: { ...os, homedir: () => (options.homeIsScratch ? scratch : home), tmpdir: () => scratch },
		'./windows-live-checks-session.cjs': live,
		...options.stubs
	};
	const globals = { Date: { now: () => world.clock.t } };
	const use = (suffix) => {
		const made = load(MODULES[suffix], { stubs, globals }).exports;
		stubs[`./windows-live-checks-${suffix}.cjs`] = made;
		return made;
	};
	world.config = use('config');
	world.steps = use('steps');
	world.typing = use('typing');
	world.tray = use('tray');
	world.useChecks = use('use');
	world.browsers = use('browsers');
	world.list = use('list');
	world.context = {
		ahk: 'ahk.exe',
		scratch,
		otherDriverReason: () => options.skip || null,
		otherDriverPids: () => options.pids || [],
		newSession: (name) => {
			const script =
				typeof options.script === 'function' ? options.script(name, world) : options.script;
			const session = new FakeSession(world, name, script || {});
			world.sessions.push(session);
			return session;
		}
	};
	world.check = (id) => {
		const found = world.list.CHECKS.find((check) => check.id === id);
		if (!found) throw new Error(`no check ${id}`);
		return found;
	};
	world.run = (id) => world.check(id).run(world.context);
	world.lines = () => compact(world.journal);
	world.dispose = () => fs.rmSync(scratch, { recursive: true, force: true });
	return world;
}

module.exports = { makeWorld };
