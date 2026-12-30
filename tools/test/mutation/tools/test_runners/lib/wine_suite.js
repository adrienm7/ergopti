// tools/test/mutation/tools/test_runners/lib/wine_suite.js

/**
 * ==============================================================================
 * MODULE: The Wine Suite Runner Without Wine
 * DESCRIPTION:
 * Loads run-ahk-wine-suite.cjs with a stand-in for the `wine` command, so its
 * batches, its clock, its report and its exit status are observed on any host.
 * ==============================================================================
 */

import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import repoPaths from '../../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../../lib/load-source.js';

export const SCRIPT = tool('test', 'run-ahk-wine-suite.cjs');
const EXTRA =
	'\nmodule.exports = { ...module.exports, runAhk, loadCheck, runSuite, parseArguments, selectedFiles, asCommand };';

/** A temporary folder removed when the test ends. */
export function temporary(t) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-wine-suite-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	return folder;
}

/** The host path of a path the runner gives to Windows. */
export const hostPath = (windows) => windows.replace(/^Z:/, '').replaceAll('\\', '/');

/**
 * A clock the test moves: Date.now and setInterval of the runner read it.
 * @returns {{globals: object, advance: function(number): void, active: function(): number, periods: number[]}}
 */
export function fakeClock() {
	let now = 1_000_000;
	const timers = new Map();
	const periods = [];
	let last = 0;
	return {
		periods,
		active: () => timers.size,
		advance(ms, step = 250) {
			for (let left = ms; left > 0; left -= step) {
				now += Math.min(step, left);
				for (const job of [...timers.values()]) job();
			}
		},
		globals: {
			Date: class extends Date {
				static now() {
					return now;
				}
			},
			setInterval(job, period) {
				periods.push(period);
				timers.set(++last, job);
				return last;
			},
			clearInterval: (id) => timers.delete(id)
		}
	};
}

/**
 * Loads the runner.
 * @param {object} t The test's context.
 * @param {object} options
 * @param {function(object): void} options.answer Plays one `wine` process: it is given
 *   the child, its arguments and options, and emits its output and its end.
 * @param {number} [options.desktops] How many desktops the session has.
 * @param {string[]} [options.argv] The command line.
 * @param {boolean} [options.main] Whether to run the command.
 * @param {object} [options.fakes] More modules to replace.
 * @param {object} [options.globals] More globals, such as a clock.
 */
export function wineSuite(t, { answer, desktops = 1, argv = [], main = false, ...more }) {
	const root = temporary(t);
	const started = [];
	const stopped = [];
	const opened = [];
	const session = {
		root,
		ahk: path.join(root, 'AutoHotkey64.exe'),
		desktops: Array.from({ length: desktops }, (_, index) => ({
			index,
			env: { DESKTOP: String(index) }
		})),
		stop: (desktop) => stopped.push(desktop.index),
		disposed: 0,
		dispose() {
			this.disposed += 1;
		}
	};
	const spawn = (command, args, options) => {
		const child = new EventEmitter();
		for (const name of ['stdout', 'stderr']) {
			child[name] = new EventEmitter();
			child[name].setEncoding = (encoding) => {
				child[name].encoding = encoding;
				return child[name];
			};
		}
		const call = { command, args, options, child };
		started.push(call);
		setImmediate(() => answer(call));
		return child;
	};
	const ended = {};
	const over = new Promise((resolve) => {
		ended.resolve = resolve;
	});
	const signals = new Map();
	const process_ = fakeProcess({
		argv: ['node', SCRIPT, ...argv],
		pid: process.pid,
		stdout: { isTTY: false },
		once: (name, handler) => signals.set(name, handler),
		exit: (code) => ended.resolve(code)
	});
	const wine = {
		openSession: (count) => {
			opened.push(count);
			return session;
		},
		windowsPath: (file) => `Z:${file.replaceAll('/', '\\')}`,
		wineVersion: () => 'wine-9.0'
	};
	const console_ = fakeConsole();
	const loaded = load(SCRIPT, {
		main,
		extra: EXTRA,
		process: process_,
		console: console_,
		globals: more.globals,
		fakes: {
			child_process: { spawn },
			fs,
			'./lib/wine-host.cjs': wine,
			...more.fakes
		}
	});
	return {
		...{ root, session, started, stopped, opened, over, signals },
		suite: loaded.exports,
		console: console_
	};
}

/** Plays a process of the suite: writes the plan and the results of the files it is given. */
export function playSuite(tests) {
	const runs = [];
	const play = ({ args, options, child }) => {
		const value = (name) => args.find((one) => one.startsWith(name))?.slice(name.length);
		const listed = value('--files=');
		const files = listed
			? fs.readFileSync(hostPath(listed), 'utf8').split('\n').filter(Boolean)
			: [args[2].replaceAll('\\', '/')];
		const names = value('--list=');
		const only = names && fs.readFileSync(hostPath(names), 'utf8').split('\n').filter(Boolean);
		runs.push({ files, only, args, owner: options.env.ERGOPTI_TEST_RUN_OWNER });
		const chosen = tests.filter(
			({ file, test }) => files.includes(file) && (!only || only.includes(test))
		);
		const out = hostPath(options.env.ERGOPTI_AHK_RESULTS_FILE);
		const say = (line) => fs.appendFileSync(out, `${line}\n`);
		say(`1..${chosen.length}`);
		if (chosen.length === 0) return child.emit('exit', 1);
		const folder = `Z:\\x\\${repoPaths.rel('ergoptia.windows').replaceAll('/', '\\')}\\tests\\`;
		fs.writeFileSync(
			hostPath(value('--dump-plan=')),
			chosen.map((one) => `m\t${folder}${one.file.replaceAll('/', '\\')}\t${one.test}\n`).join('')
		);
		let failed = false;
		for (const [index, one] of chosen.entries()) {
			say(`RUNNING ${index + 1}/${chosen.length} - ${one.test}`);
			if (one.does === 'crash') {
				child.stderr.emit('data', 'boom');
				return child.emit('exit', 5);
			}
			if (one.does === 'hang') return undefined;
			failed ||= one.does === 'fail';
			const directive = one.does === 'skip' ? ' # SKIP NOT EXECUTED: no device' : '';
			say(`${one.does === 'fail' ? 'not ok' : 'ok'} ${index + 1} - ${one.test}${directive}`);
			say(`# duration_ms ${index + 1} 2.000`);
		}
		return child.emit('exit', failed ? 1 : 0);
	};
	return { play, runs };
}

export { REPO };
