// tools/maintainer/windows-live-checks-session.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, one driver
 * DESCRIPTION:
 * Boots a private driver under the live harness, sends it commands and real keys,
 * follows its restarts, reads the logs and the configuration it wrote, and stops
 * every process it started. windows-live-checks.cjs says how the checks use it.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');
const { spawn, spawnSync } = require('child_process');
const crypto = require('node:crypto');
const repoPaths = require('../lib/repo-paths.cjs');
const { app } = require('../lib/product/identifiers.cjs');
const { formerFolders } = require('../lib/product/products.cjs');
const AppDirs = require('../test/lib/app-dirs.cjs');
const {
	createStartupCodeFixture,
	prepareStartupPersonalInclude,
	STARTUP_SCRATCH_REMOVAL
} = require('../test/lib/ahk-startup-fixture.cjs');

const WINDOWS = repoPaths.abs('ergoptia.windows');
const LIVE_SOURCES = ['live_harness.ahk', 'live_checks.ahk'];
// A driver runs as its script under AutoHotkey or as its own executable; an
// installed one may still carry a name the application had before.
const DRIVER_FILES = [app.name, ...formerFolders().map((former) => former.file_stem)].flatMap(
	(stem) => [`${stem}.ahk`.toLowerCase(), `${stem}.exe`.toLowerCase()]
);
const COMMAND_TIMEOUT_MS = 180000;
const BOOT_TIMEOUT_MS = 120000;

/**
 * Pauses without blocking the event loop.
 * @param {number} ms Milliseconds.
 * @returns {Promise<void>}
 */
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

/**
 * Lists the processes whose command line contains a marker.
 * @param {string} marker A distinctive fragment of the command line.
 * @returns {{pid: number, name: string, command: string}[]}
 */
function processesMatching(marker) {
	const script =
		"Get-CimInstance Win32_Process | Where-Object { $_.CommandLine -like '*" +
		marker.replace(/'/g, "''") +
		'*\' } | ForEach-Object { "$($_.ProcessId)`t$($_.Name)`t$($_.CommandLine)" }';
	const out = spawnSync('powershell.exe', ['-NoProfile', '-Command', script], {
		encoding: 'utf8',
		windowsHide: true
	});
	return out.stdout
		.split(/\r?\n/)
		.filter(Boolean)
		.map((line) => {
			const [pid, name, ...command] = line.split('\t');
			return { pid: Number(pid), name, command: command.join('\t') };
		});
}

/**
 * The other drivers on this desktop (the maintainer's own, a build
 * under test), not the private ones this tool starts.
 * @param {string} scratch This run's scratch folder.
 * @returns {number[]} Their pids.
 */
function otherDriverPids(scratch) {
	return processesMatching('')
		.filter(
			(p) =>
				DRIVER_FILES.some((file) => p.command.toLowerCase().includes(file)) &&
				(/^AutoHotkey/i.test(p.name) || DRIVER_FILES.includes(p.name.toLowerCase())) &&
				!p.command.includes(path.basename(scratch))
		)
		.map((p) => p.pid);
}

/**
 * Whether a process still exists.
 * @param {number} pid Process id.
 * @returns {boolean}
 */
function alive(pid) {
	try {
		process.kill(pid, 0);
		return true;
	} catch {
		return false;
	}
}

/** One isolated driver and the command channel to it. */
class LiveSession {
	/**
	 * @param {string} ahk Interpreter path.
	 * @param {string} scratch Exclusive scratch folder.
	 * @param {string} name Label used in the folder and the report.
	 * @param {Object<string, string|null>} [overlay] Driver sources to replace in the
	 *     private copy, by path under windows/ (null: a file that did not exist).
	 */
	constructor(ahk, scratch, name, overlay = {}) {
		this.overlay = overlay;
		this.ahk = ahk;
		this.scratch = scratch;
		this.name = name;
		this.root = path.join(scratch, name);
		this.live = path.join(this.root, 'live');
		this.nextId = 1;
		this.child = null;
		this.code = null;
		this.wrapper = '';
		fs.mkdirSync(this.live, { recursive: true });
	}

	/** The folder of the driver's configuration. */
	get config() {
		return path.join(this.root, 'config');
	}

	/** The driver's log folder. */
	get logs() {
		return path.join(this.root, ...AppDirs.segments('logs.windows', 'windows'));
	}

	/**
	 * Writes a configuration file before the boot.
	 * @param {string} relative Path under the configuration folder.
	 * @param {string} text File content.
	 */
	seed(relative, text) {
		const file = path.join(this.config, relative);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}

	/**
	 * Stages the clicks the driver makes while it starts (see LiveShellHook).
	 * @param {string[][]} rows One array of path specifiers per click.
	 */
	stageStartupClicks(rows) {
		fs.writeFileSync(
			path.join(this.live, 'shell.txt'),
			rows.map((row) => ['click', ...row].join('\t')).join('\n') + '\n'
		);
	}

	/**
	 * Reads what the startup clicks reported.
	 * @returns {string[]} One "clicked<TAB>caption" or "failed<TAB>reason" line per click.
	 */
	startupClickReport() {
		const file = path.join(this.live, 'shell-result.txt');
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8').split(/\r?\n/).filter(Boolean) : [];
	}

	/**
	 * Starts the driver and waits until it serves commands.
	 * @param {object} [options] env: extra environment; expectReload: the boot itself requests a reload.
	 * @returns {Promise<number>} The serving pid.
	 */
	async start(options = {}) {
		if (!this.code) this.code = createStartupCodeFixture(path.join(this.root, 'code'), WINDOWS);
		for (const [relative, text] of Object.entries(this.overlay)) {
			const target = path.join(this.code.windows, relative);
			if (text === null) fs.rmSync(target, { force: true });
			else fs.writeFileSync(target, text);
		}
		this.wrapper = path.join(this.code.windows, `.ergopti_live_${process.pid}_${this.name}.ahk`);
		const sources = LIVE_SOURCES.map((file) =>
			fs.readFileSync(path.join(WINDOWS, 'tests', 'live', file), 'utf8').replace(/^\uFEFF/, '')
		).join('\n');
		// The live sources register their commands at top level, so they must run
		// before the driver's own auto-execute section, which never returns here.
		fs.writeFileSync(
			this.wrapper,
			'\uFEFF#Requires AutoHotkey v2.0+\n_DriverStartupSmokeInspect := LiveServe\n' +
				'_DriverStartupSmokeInspectShell := LiveShellHook\n' +
				sources +
				`\n#Include ${app.ahk}\n`,
			'utf8'
		);
		prepareStartupPersonalInclude(this.code.windows, this.config);
		this.env = {
			...process.env,
			LOCALAPPDATA: this.root,
			ERGOPTI_STARTUP_SMOKE_DIR: this.root,
			ERGOPTI_STARTUP_SMOKE_NONCE: crypto.randomBytes(16).toString('hex'),
			// A session owns real input only on a desktop with no other driver. Beside
			// one it boots paused; the driver itself refuses a request made beside it.
			ERGOPTI_STARTUP_SMOKE_LIVE_INPUT: otherDriverPids(this.scratch).length === 0 ? '1' : '',
			...(options.env || {})
		};
		this.child = spawn(this.ahk, ['/ErrorStdOut', this.wrapper], {
			cwd: this.code.windows,
			env: this.env,
			stdio: ['ignore', 'pipe', 'pipe'],
			windowsHide: false
		});
		this.output = '';
		this.child.stdout.on('data', (chunk) => (this.output += chunk));
		this.child.stderr.on('data', (chunk) => (this.output += chunk));
		// A reload requested while it starts replaces the first process before it serves.
		this.reloading = Boolean(options.expectReload);
		try {
			return await this.awaitServing(0, BOOT_TIMEOUT_MS);
		} finally {
			this.reloading = false;
		}
	}

	/**
	 * Waits for a serving driver whose pid differs from `previous`.
	 * @param {number} previous Pid to move away from, 0 for none.
	 * @param {number} timeoutMs Limit.
	 * @returns {Promise<number>} The serving pid.
	 */
	async awaitServing(previous, timeoutMs) {
		const file = path.join(this.live, 'alive.txt');
		const deadline = Date.now() + timeoutMs;
		while (Date.now() < deadline) {
			if (fs.existsSync(file)) {
				const pid = Number(fs.readFileSync(file, 'utf8').trim());
				if (pid > 0 && pid !== previous && alive(pid)) return pid;
			}
			if (this.child && this.child.exitCode !== null && !this.reloading)
				throw new Error(
					`the driver exited with ${this.child.exitCode} before serving:\n${this.output.slice(-2000)}`
				);
			await sleep(100);
		}
		throw new Error(`no driver served within ${timeoutMs} ms:\n${this.output.slice(-2000)}`);
	}

	/** Size and time stamps of what a busy driver changes: configuration, logs, serving pid. */
	activityStamp() {
		const parts = [];
		const cfg = path.join(this.config, 'autohotkey', 'config.toml');
		if (fs.existsSync(cfg)) {
			const stat = fs.statSync(cfg);
			parts.push(`${stat.size}:${stat.mtimeMs}`);
		}
		if (fs.existsSync(this.logs))
			for (const name of fs.readdirSync(this.logs))
				parts.push(`${name}:${fs.statSync(path.join(this.logs, name)).size}`);
		const alivePath = path.join(this.live, 'alive.txt');
		parts.push(fs.existsSync(alivePath) ? fs.readFileSync(alivePath, 'utf8').trim() : '');
		return parts.join('|');
	}

	/**
	 * Waits until the driver is quiet: it answers a command (so no click is still
	 * running on its only thread), and its configuration, logs and serving pid
	 * have not changed for `quietMs`. A reload that starts meanwhile is followed.
	 * @param {number} pid The pid serving before the command.
	 * @param {object} [options] quietMs, maxMs.
	 * @returns {Promise<{pid: number, reloaded: boolean}>} The serving pid and whether it changed.
	 */
	async quiesce(pid, { quietMs = 2500, maxMs = 120000 } = {}) {
		let current = pid;
		let reloaded = false;
		let last = this.activityStamp();
		let since = Date.now();
		const deadline = Date.now() + maxMs;
		const alivePath = path.join(this.live, 'alive.txt');
		this.reloading = true;
		try {
			while (Date.now() < deadline) {
				await sleep(150);
				if (!alive(current)) {
					current = await this.awaitServing(current, BOOT_TIMEOUT_MS);
					reloaded = true;
					since = Date.now();
				}
				const serving = fs.existsSync(alivePath)
					? Number(fs.readFileSync(alivePath, 'utf8').trim())
					: current;
				if (serving !== current && serving > 0 && alive(serving)) {
					current = serving;
					reloaded = true;
				}
				const stamp = this.activityStamp();
				if (stamp !== last) {
					last = stamp;
					since = Date.now();
					continue;
				}
				if (Date.now() - since < quietMs) continue;
				// A successor still loading logs nothing for seconds: two live processes
				// of this session mean a reload is under way.
				if (this.processes().length > 1) {
					since = Date.now();
					continue;
				}
				// Quiet logs do not prove an idle thread: a click may be inside a long
				// native call. Only an answered command does.
				try {
					await this.run('info', [], Math.max(5000, deadline - Date.now()));
				} catch (error) {
					if (alive(current)) throw error;
					continue;
				}
				const after = this.activityStamp();
				if (after === last) return { pid: current, reloaded };
				last = after;
				since = Date.now();
			}
			throw new Error(`the driver was still busy after ${maxMs} ms`);
		} finally {
			this.reloading = false;
		}
	}

	/**
	 * Runs one command in the driver.
	 * @param {string} name Registered command.
	 * @param {string[]} [args] Arguments.
	 * @param {number} [timeoutMs] Limit.
	 * @param {object} [options] followReload: a command that starts a reload may
	 *     end with its process, so no answer then returns null instead of failing.
	 * @returns {Promise<string|null>} The command's detail line.
	 */
	async run(name, args = [], timeoutMs = COMMAND_TIMEOUT_MS, options = {}) {
		const servingPath = path.join(this.live, 'alive.txt');
		const serving = fs.existsSync(servingPath)
			? Number(fs.readFileSync(servingPath, 'utf8').trim())
			: 0;
		const id = String(this.nextId++);
		const result = path.join(this.live, `res-${id}.txt`);
		const stage = path.join(this.live, `cmd.tmp${id}`);
		fs.writeFileSync(stage, [id, name, ...args].join('\t') + '\n');
		fs.renameSync(stage, path.join(this.live, 'cmd.txt'));
		const deadline = Date.now() + timeoutMs;
		while (Date.now() < deadline) {
			if (fs.existsSync(result)) {
				let text = null;
				try {
					text = fs.readFileSync(result, 'utf8');
				} catch {
					// The driver is replacing the file at this moment: read it again.
				}
				if (text !== null) {
					const [state, ...detail] = text.replace(/\r?\n$/, '').split('\t');
					if (state === 'ok') return detail.join('\t');
					throw new Error(`${name}: ${detail.join('\t')}`);
				}
			}
			if (options.followReload && serving > 0 && !alive(serving)) return null;
			await sleep(40);
		}
		throw new Error(`${name}: no answer within ${timeoutMs} ms`);
	}

	/**
	 * Types into the window that has the keyboard focus, from a separate hook-free
	 * process (tests/live/typist.ahk), so the driver sees the input as a person's.
	 * @param {string[][]} lines [kind, argument] pairs: key, text, wait, gap.
	 * @param {number} [timeoutMs] Limit for the whole script.
	 */
	type(lines, timeoutMs = 120000) {
		const script = path.join(this.live, `typist-${this.nextId++}.txt`);
		fs.writeFileSync(script, lines.map((line) => line.join('\t')).join('\n') + '\n');
		const out = spawnSync(
			this.ahk,
			['/ErrorStdOut', path.join(WINDOWS, 'tests', 'live', 'typist.ahk'), script],
			{ encoding: 'utf8', timeout: timeoutMs, windowsHide: true }
		);
		if (out.status !== 0)
			throw new Error(`the typist exited with ${out.status}: ${out.stdout}${out.stderr}`);
	}

	/**
	 * Every ERROR or FATAL line the driver logged so far.
	 * @returns {string[]}
	 */
	loggedErrors() {
		const found = [];
		if (!fs.existsSync(this.logs)) return found;
		for (const name of fs.readdirSync(this.logs)) {
			if (!name.endsWith('.log') || name.includes('errors_')) continue;
			for (const line of fs.readFileSync(path.join(this.logs, name), 'utf8').split(/\r?\n/))
				if (/\[(ERROR|FATAL)\]/.test(line)) found.push(line.trim());
		}
		return found;
	}

	/**
	 * Every log line that contains a fragment.
	 * @param {string} fragment Text to find.
	 * @returns {string[]}
	 */
	logLines(fragment) {
		// A line reaches both the day log and its module's log: count it once.
		const found = new Set();
		if (!fs.existsSync(this.logs)) return [];
		for (const name of fs.readdirSync(this.logs)) {
			if (!name.endsWith('.log') || name.includes('errors_')) continue;
			for (const line of fs.readFileSync(path.join(this.logs, name), 'utf8').split(/\r?\n/))
				if (line.includes(fragment)) found.add(line.trim());
		}
		return [...found];
	}

	/**
	 * The configuration file the driver writes, as text.
	 * @returns {string} The content, or '' when absent.
	 */
	configText() {
		const file = path.join(this.config, 'autohotkey', 'config.toml');
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '') : '';
	}

	/** Every process of this session, the wrapper's successors included. */
	processes() {
		return processesMatching(path.basename(this.wrapper)).filter((p) => /AutoHotkey/i.test(p.name));
	}

	/** Stops the driver and everything it started, then removes the private tree. */
	async stop() {
		try {
			fs.writeFileSync(path.join(this.live, 'stop.txt'), 'stop\n');
		} catch {
			// The folder may be gone already.
		}
		const deadline = Date.now() + 8000;
		while (Date.now() < deadline && this.wrapper && this.processes().length > 0) await sleep(200);
		for (const p of this.wrapper ? this.processes() : []) {
			spawnSync('taskkill.exe', ['/PID', String(p.pid), '/T', '/F'], { windowsHide: true });
		}
		if (this.child && this.child.exitCode === null) this.child.kill();
	}

	/**
	 * Stops the driver and boots it again over the same profile, as a user who quits
	 * and starts the application. The configuration and logs stay.
	 * @param {object} [options] startupClicks: rows to click while it starts; env, expectReload as for start().
	 * @returns {Promise<number>} The serving pid.
	 */
	async restart(options = {}) {
		await this.stop();
		for (const name of fs.readdirSync(this.live))
			fs.rmSync(path.join(this.live, name), { force: true });
		// The readiness receipt is created exclusively, once per started process tree.
		fs.rmSync(path.join(this.root, 'ready.json'), { force: true });
		this.nextId = 1;
		this.child = null;
		if (options.startupClicks) this.stageStartupClicks(options.startupClicks);
		return this.start(options);
	}

	/** Releases the code fixture's junctions; the caller deletes the scratch tree. */
	release() {
		if (this.code) this.code.close();
		this.code = null;
	}
}

/**
 * Removes the scratch folder of a run, once its sessions are stopped and released.
 * @param {string} scratch The folder.
 */
const removeScratch = (scratch) => fs.rmSync(scratch, STARTUP_SCRATCH_REMOVAL);

module.exports = { LiveSession, WINDOWS, otherDriverPids, processesMatching, removeScratch, sleep };
