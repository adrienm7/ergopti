// tools/build/while-progressing.cjs

/**
 * ==============================================================================
 * MODULE: Run While It Progresses
 * DESCRIPTION:
 * Runs a command and ends it when it does nothing any more, whatever the speed
 * of the machine.
 *
 * FEATURES & RATIONALE:
 * 1. Progress is a line printed or a change in the folder the command writes. A
 *    wall clock judged the machine: a stalled disk turned a correct build red.
 * 2. The time without progress is counted in turns of this process. When the whole
 *    machine freezes, no turn passes, and the command is not blamed for it.
 * 3. A command that is ended says so, with the last line it printed.
 *
 * USAGE:
 *   node while-progressing.cjs --folder=<written folder> -- <command> [argument …]
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { stopTree } = require('../mutation/process-tree.cjs');

const TURN_MS = 1000;
/** Turns in a row without progress that end the command: a minute. */
const IDLE_TURNS = 60;
/** What `timeout` answers for a command it ended. */
const ENDED_STATUS = 124;
/** The end of what was printed that is kept, to quote its last line. */
const SAID_KEPT = 4096;
/** The exit code of a run that one of these signals ends. */
const SIGNAL_STATUS = { SIGINT: 130, SIGTERM: 143 };

/**
 * What a folder holds, in a text that changes with it.
 * @param {string} folder The folder, which may not exist yet.
 * @returns {string} The entries, their bytes and the latest change.
 */
function printOf(folder) {
	let entries = 0;
	let bytes = 0;
	let latest = 0;
	const waiting = [folder];
	while (waiting.length > 0) {
		const at = waiting.pop();
		let found;
		try {
			found = fs.readdirSync(at, { withFileTypes: true });
		} catch (error) {
			// The command may remove what is being read.
			if (error.code === 'ENOENT' || error.code === 'ENOTDIR') continue;
			throw error;
		}
		for (const entry of found) {
			const file = path.join(at, entry.name);
			const stat = fs.lstatSync(file, { throwIfNoEntry: false });
			if (!stat) continue;
			entries++;
			bytes += stat.size;
			latest = Math.max(latest, stat.mtimeMs);
			if (entry.isDirectory()) waiting.push(file);
		}
	}
	return `${entries} ${bytes} ${latest}`;
}

/**
 * The last line that says something.
 * @param {string} text What was printed.
 * @returns {string} That line, or an empty text.
 */
const lastLine = (text) => text.trimEnd().split('\n').pop().trim();

/**
 * Runs a command until it ends, or until it has not progressed for a while.
 * @param {string[]} command The program and its arguments.
 * @param {string} folder The folder it writes.
 * @param {object} [host] What the tests replace.
 * @returns {Promise<number>} Its exit code, ENDED_STATUS when it was ended.
 */
function runWhileProgressing([program, ...args], folder, host = {}) {
	const { start = spawn, stop = stopTree, print = printOf, every = setInterval } = host;
	const { out = process.stdout, err = process.stderr } = host;
	return new Promise((resolve, reject) => {
		// In a group of its own, so that everything it started can be ended with it.
		const child = start(program, args, {
			stdio: ['ignore', 'pipe', 'pipe'],
			detached: process.platform !== 'win32'
		});
		let said = '';
		let heard = false;
		let idle = 0;
		let seen = print(folder);
		let ended = false;
		const relay = (stream, to) =>
			stream.on('data', (piece) => {
				heard = true;
				said = (said + piece).slice(-SAID_KEPT);
				to.write(piece);
			});
		relay(child.stdout, out);
		relay(child.stderr, err);
		const turns = every(() => {
			const now = heard ? seen : print(folder);
			idle = heard || now !== seen ? 0 : idle + 1;
			heard = false;
			seen = now;
			if (idle < IDLE_TURNS || ended) return;
			ended = true;
			stop(child.pid);
		}, TURN_MS);
		const interrupted = (signal) => {
			stop(child.pid);
			process.exit(SIGNAL_STATUS[signal]);
		};
		for (const signal of Object.keys(SIGNAL_STATUS)) process.once(signal, interrupted);
		const finish = (settle) => {
			clearInterval(turns);
			for (const signal of Object.keys(SIGNAL_STATUS)) process.off(signal, interrupted);
			settle();
		};
		child.on('error', (error) => finish(() => reject(error)));
		child.on('close', (status) =>
			finish(() => {
				if (ended) {
					const seconds = (IDLE_TURNS * TURN_MS) / 1000;
					err.write(
						`\nERROR: stopped after ${seconds} s without progress; its last line: ${lastLine(said) || 'none'}\n`
					);
				}
				resolve(ended ? ENDED_STATUS : (status ?? 1));
			})
		);
	});
}

/**
 * Reads the command line.
 * @param {string[]} argv `--folder=<folder> -- <command> …`.
 * @returns {{folder: string, command: string[]}} The folder and the command.
 */
function readArguments([option = '', separator, ...command]) {
	const folder = /^--folder=(.+)$/.exec(option)?.[1];
	if (!folder || separator !== '--' || command.length === 0)
		throw new Error('usage: while-progressing.cjs --folder=<folder> -- <command> [argument …]');
	return { folder, command };
}

module.exports = { ENDED_STATUS, IDLE_TURNS, printOf, runWhileProgressing };

if (require.main === module) {
	const { folder, command } = readArguments(process.argv.slice(2));
	runWhileProgressing(command, folder).then(
		(status) => process.exit(status),
		(error) => {
			console.error(`ERROR: ${error.message}`);
			process.exit(1);
		}
	);
}
