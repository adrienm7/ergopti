// tools/mutation/ahk-process.cjs

/**
 * ==============================================================================
 * MODULE: Mutant Processes
 * DESCRIPTION:
 * Runs one trimmed AutoHotkey runner on a Wine desktop and says how each of its
 * tests ended.
 *
 * FEATURES & RATIONALE:
 * 1. The Wine server of a desktop stays up between runs: starting it again
 *    costs as much as the tests of most mutants.
 * 2. A run ends at the first failure of a test it was asked to watch: one is
 *    enough to kill a mutant.
 * 3. A process a run leaves behind could answer for the next mutant, so the
 *    whole desktop is stopped when there is one.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { joinResults } = require('../test/lib/wine-batch-results.cjs');
const wine = require('../test/lib/wine-host.cjs');

const POLL_MS = 40;
// What Wine itself runs on an idle desktop.
const WINE_SERVICES =
	/^(?:wineserver|services\.exe|winedevice\.exe|explorer\.exe|plugplay\.exe|svchost\.exe|rpcss\.exe|conhost\.exe|tabtip\.exe|start\.exe)/;

/** Whether a program of a desktop outlived the run that started it. */
function leftBehind(desktop) {
	const prefix = `WINEPREFIX=${desktop.env.WINEPREFIX}\0`;
	return fs.readdirSync('/proc').some((pid) => {
		if (!/^\d+$/.test(pid)) return false;
		try {
			if (!`${fs.readFileSync(`/proc/${pid}/environ`, 'utf8')}\0`.includes(prefix)) return false;
			const name = fs.readFileSync(`/proc/${pid}/comm`, 'utf8').trim();
			const ended = /^State:\s+[ZX]/m.test(fs.readFileSync(`/proc/${pid}/status`, 'utf8'));
			return !ended && !WINE_SERVICES.test(name);
		} catch (error) {
			// The process ended while it was read, or belongs to another user.
			if (['ENOENT', 'ESRCH', 'EACCES'].includes(error.code)) return false;
			throw error;
		}
	});
}

/** The ordinals of the failed tests of a TAP text. */
const failures = (tap) =>
	[...tap.matchAll(/^not ok (\d+) - /gm)].map(([, ordinal]) => Number(ordinal));

/**
 * Runs one script to its end, or until it is told to stop.
 * @param {object} session Open wine-host session.
 * @param {object} desktop One of its desktops.
 * @param {string} runner Absolute path of the script, in its windows/tests folder.
 * @param {{dir: string, args?: string[], env: object, stop: () => string|null}} options
 *   dir receives output.txt; stop is asked at each poll and names why to end.
 * @returns {Promise<{end: string, ms: number, output: string}>} end is « exit » or what stop said.
 */
async function runScript(session, desktop, runner, { dir, args = [], env, stop }) {
	const file = path.join(dir, 'output.txt');
	// A child the script leaves behind would hold a pipe open; a file is held by nobody.
	const output = fs.openSync(file, 'w');
	const started = Date.now();
	const child = spawn('wine', [session.ahk, '/ErrorStdOut', path.basename(runner), ...args], {
		cwd: path.dirname(runner),
		env: { ...desktop.env, ...env },
		stdio: ['ignore', output, output]
	});
	fs.closeSync(output);
	const gone = new Promise((resolve, reject) => {
		child.on('error', reject);
		child.on('exit', () => resolve('exit'));
	});
	let timer = null;
	const told = new Promise((resolve) => {
		timer = setInterval(() => {
			const reason = stop();
			if (reason) resolve(reason);
		}, POLL_MS);
	});
	const end = await Promise.race([gone, told]).finally(() => clearInterval(timer));
	const ms = Date.now() - started;
	if (end !== 'exit') {
		child.kill('SIGKILL');
		await gone;
	}
	if (leftBehind(desktop)) session.stop(desktop);
	return { end, ms, output: fs.readFileSync(file, 'utf8') };
}

/**
 * Runs a test runner to its end, its first watched failure or its deadline.
 * @param {object} session Open wine-host session.
 * @param {object} desktop One of its desktops.
 * @param {string} runner Absolute path of the runner.
 * @param {{files: string[], names?: string[], watched?: Set<string>, limitMs: number, env?: object}} options
 *   files and names select the tests; the run ends when a watched one fails.
 * @returns {Promise<{tests: object[], ms: number, end: 'exit'|'failure'|'limit', fatal: boolean, unreadable: boolean, output: string}>}
 *   fatal: the script raised while loading; unreadable: it did not compile.
 */
async function runTests(session, desktop, runner, options) {
	const dir = fs.mkdtempSync(path.join(session.root, 'mutant-'));
	const at = (name) => path.join(dir, name);
	const read = (name) => (fs.existsSync(at(name)) ? fs.readFileSync(at(name), 'utf8') : '');
	const args = [
		`--files=${wine.windowsPath(at('files.txt'))}`,
		`--dump-plan=${wine.windowsPath(at('plan.tsv'))}`
	];
	fs.writeFileSync(at('files.txt'), `${options.files.join('\n')}\n`);
	if (options.names) {
		fs.writeFileSync(at('names.txt'), `${options.names.join('\n')}\n`);
		args.push(`--list=${wine.windowsPath(at('names.txt'))}`);
	}
	const watched = (tap) => {
		if (!options.watched) return false;
		const plan = joinResults(read('plan.tsv'), '');
		return failures(tap).some((ordinal) => options.watched.has(plan[ordinal - 1]?.test));
	};
	const deadline = Date.now() + options.limitMs;
	let size = 0;
	const { end, ms, output } = await runScript(session, desktop, runner, {
		dir,
		args,
		env: { ...options.env, ERGOPTI_AHK_RESULTS_FILE: wine.windowsPath(at('results.tap')) },
		stop: () => {
			const tap = read('results.tap');
			const grown = tap.length !== size;
			size = tap.length;
			if (grown && watched(tap)) return 'failure';
			return Date.now() > deadline ? 'limit' : null;
		}
	});
	const tap = read('results.tap');
	const result = {
		tests: joinResults(read('plan.tsv'), tap),
		ms,
		end,
		fatal: /^not ok 0 - FATAL/m.test(tap),
		unreadable: tap === '' && / : ==> /.test(output),
		output
	};
	fs.rmSync(dir, { recursive: true, force: true });
	return result;
}

module.exports = { runScript, runTests };
