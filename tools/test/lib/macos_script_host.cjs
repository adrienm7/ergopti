// tools/test/lib/macos_script_host.cjs

/**
 * ==============================================================================
 * MODULE: A Private Mac For The Shipped Shell Scripts
 * DESCRIPTION:
 * Runs a macOS shell script of the driver in a folder of its own: its HOME, its
 * temporary folder, and small doubles in place of the commands only a Mac has.
 *
 * FEATURES & RATIONALE:
 * 1. The script under test is a copy of the shipped one where only the absolute
 *    paths of native commands (/usr/bin/stat, scutil, PlistBuddy) name their
 *    double: everything else is the text users run.
 * 2. Every double writes its name and arguments to one log, so a test states
 *    which native action happened, in which order, and which one did not.
 * 3. The environment is built from nothing: a relay or a certificate variable
 *    of the machine that runs the tests never reaches the script.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn, spawnSync } = require('node:child_process');
const { HANG_BOUND_MS } = require('./hang-bound.cjs');

const SYSTEM_PATH = '/usr/bin:/bin:/usr/sbin:/sbin';

/** Quotes a value for a POSIX shell. */
const quote = (value) => `'${String(value).replaceAll("'", "'\\''")}'`;

/** The first program of that name on PATH, or null. */
function findProgram(name) {
	const found = (process.env.PATH || '')
		.split(path.delimiter)
		.map((folder) => path.join(folder, name))
		.find((file) => fs.existsSync(file));
	return found ? fs.realpathSync(found) : null;
}

/** One private folder where shipped scripts run. */
class MacosScriptHost {
	constructor(label) {
		const temporary = fs.realpathSync(os.tmpdir());
		this.root = fs.mkdtempSync(path.join(temporary, `ergopti-${label}-`));
		this.bin = this.folder('bin');
		this.home = this.folder('home');
		this.temporary = this.folder('tmp');
		this.log = path.join(this.root, 'calls.log');
		this.python = findProgram('python3');
		fs.writeFileSync(this.log, '');
	}

	/** Creates a folder of the host and returns its path. */
	folder(...parts) {
		const folder = path.join(this.root, ...parts);
		fs.mkdirSync(folder, { recursive: true });
		return folder;
	}

	/** Writes a file, creating its folder. */
	write(file, content, mode = 0o644) {
		const target = path.resolve(this.root, file);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, content);
		fs.chmodSync(target, mode);
		return target;
	}

	/**
	 * Installs a double on PATH.
	 * @param {string} name The command.
	 * @param {string} [body] What it does after it noted its call, in sh.
	 * @returns {string} Its path.
	 */
	double(name, body = '') {
		// One write per call: concurrent doubles never mix their lines.
		const note = `{ line=${quote(name)}; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(this.log)}; }`;
		return this.write(path.join(this.bin, name), `#!/bin/sh\n${note}\n${body}\n`, 0o755);
	}

	/** Installs a double written in Python. */
	pythonDouble(name, body) {
		const code = this.write(path.join('python', `${name}.py`), body);
		return this.double(name, `exec ${quote(this.python)} ${quote(code)} "$@"`);
	}

	/**
	 * Installs a double that does the real work, save for the calls whose
	 * arguments match the shell pattern it is told to refuse.
	 * @param {string} name The command.
	 * @returns {(pattern: string) => void} What refuses a pattern; '' refuses nothing.
	 */
	refusing(name) {
		const told = path.join(this.root, `${name}-refuses`);
		fs.writeFileSync(told, '');
		this.double(
			name,
			`case "$*" in $(cat ${quote(told)})) exit 1 ;; esac\nexec ${quote(findProgram(name))} "$@"`
		);
		return (pattern) => fs.writeFileSync(told, pattern);
	}

	/** The noted calls, those of one command when named; each is its words. */
	calls(name) {
		const all = fs.readFileSync(this.log, 'utf8').split('\n').slice(0, -1);
		const words = all.map((line) => line.split('|'));
		return name ? words.filter((call) => call[0] === name).map((call) => call.slice(1)) : words;
	}

	/** Forgets the calls noted so far. */
	forget() {
		fs.writeFileSync(this.log, '');
	}

	/**
	 * Copies shipped scripts into one folder, their native commands ported.
	 * @param {string[]} sources The shipped files.
	 * @param {string} folder Where, under the host's root.
	 * @param {Object<string, string|{text: string}>} natives Double by absolute native path;
	 *   { text } is written as it is, for a path inside a longer word.
	 */
	port(sources, folder, natives = {}) {
		const missing = new Set(Object.keys(natives));
		for (const source of sources) {
			let text = fs.readFileSync(source, 'utf8');
			for (const [native, double] of Object.entries(natives)) {
				if (text.includes(native)) missing.delete(native);
				text = text.replaceAll(native, () => double.text ?? quote(double));
			}
			this.write(path.join(folder, path.basename(source)), text, fs.statSync(source).mode & 0o777);
		}
		// A command the scripts spell otherwise now would reach the real machine.
		if (missing.size > 0) throw new Error(`no script names ${[...missing].join(', ')}`);
		return path.join(this.root, folder);
	}

	/**
	 * Runs a command with the host's environment.
	 * @param {string} program Its interpreter or itself.
	 * @param {string[]} args Its arguments.
	 * @param {Object<string, string>} [environment] What this run adds; undefined removes.
	 * @param {object} [options] More options of spawnSync.
	 */
	run(program, args, environment = {}, options = {}) {
		const env = {
			HOME: this.home,
			TMPDIR: this.temporary,
			PATH: `${this.bin}:${SYSTEM_PATH}`,
			LC_ALL: process.platform === 'darwin' ? 'en_US.UTF-8' : 'C.UTF-8',
			...environment
		};
		for (const [name, value] of Object.entries(env)) if (value === undefined) delete env[name];
		return spawnSync(program, args, {
			cwd: this.root,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			...options,
			env
		});
	}

	/** Removes the whole host. */
	dispose() {
		fs.rmSync(this.root, { recursive: true, force: true });
	}
}

/**
 * Starts a command in a group of its own and signals the group once a file says
 * that the command waits.
 * @param {MacosScriptHost} host
 * @param {string[]} command Its interpreter and arguments.
 * @param {{waited: string, signal: string, environment?: object}} when
 * @returns {Promise<number|string>} Its status, or the signal that ended it.
 */
async function signalled(host, [program, ...args], { waited, signal, environment = {} }) {
	fs.rmSync(waited, { force: true });
	const child = spawn(program, args, {
		cwd: host.root,
		detached: true,
		env: {
			HOME: host.home,
			TMPDIR: host.temporary,
			PATH: `${host.bin}:/usr/bin:/bin`,
			...environment
		},
		stdio: 'ignore'
	});
	const ended = new Promise((resolve, reject) => {
		child.on('error', reject);
		child.on('exit', (status, by) => resolve(by || status));
	});
	const watch = setInterval(() => {
		if (!fs.existsSync(waited)) return;
		clearInterval(watch);
		process.kill(-child.pid, signal);
	}, 20);
	return ended.finally(() => clearInterval(watch));
}

/**
 * Runs named scenarios one after the other, each on its own host, and stops at
 * the first that fails.
 * @param {string} label The name of the group, in the output and the folders.
 * @param {[string, (host: MacosScriptHost) => (void|Promise<void>)][]} scenarios Name and body.
 */
async function runScenarios(label, scenarios) {
	for (const [name, body] of scenarios) {
		const host = new MacosScriptHost(label);
		try {
			await body(host);
			console.log(`ok ${label}: ${name}`);
		} catch (error) {
			console.error(`FAIL ${label}: ${name}\n${error.stack}`);
			process.exitCode = 1;
			return;
		} finally {
			host.dispose();
		}
	}
	console.log(`All ${scenarios.length} ${label} scenarios passed.`);
}

module.exports = { findProgram, MacosScriptHost, quote, runScenarios, signalled };
