// src/observer.cjs

/**
 * ==============================================================================
 * MODULE: Observer Of A Check
 * DESCRIPTION:
 * Runs one check and tells every repository file it read.
 *
 * FEATURES & RATIONALE:
 * 1. Under strace on Linux, which sees every program. Elsewhere, and for a check that
 *    fails under strace, the reads of Node alone.
 * 2. strace holds a signal back until its program ends, so the time limit ends the
 *    whole group, which Windows does not have.
 * ==============================================================================
 */

'use strict';

const { spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const { temporaryPrefix } = require('./identity.cjs');
const { filesRead } = require('./strace_reads.cjs');
const { watchedEnvironment, watchedReads } = require('./watch.cjs');

const TRACE = ['-f', '-qq', '-y', '-e', 'trace=execve,open,openat', '-o'];

/** Runs a body with a folder of its own. */
async function inFolder(body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), temporaryPrefix('observed')));
	try {
		return await body(folder);
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/**
 * Runs a program; whether it ended well.
 * @param {{command: string, args: string[], shell: boolean}} program
 * @param {{cwd: string, env?: NodeJS.ProcessEnv, timeoutMs: number}} options
 * @returns {Promise<boolean>}
 */
function endsWell({ command, args, shell }, { cwd, env = process.env, timeoutMs }) {
	return new Promise((resolve, reject) => {
		const detached = process.platform !== 'win32';
		const child = spawn(command, args, { cwd, env, stdio: 'ignore', detached, shell });
		const limit = setTimeout(
			() => (detached ? process.kill(-child.pid, 'SIGKILL') : child.kill()),
			timeoutMs
		);
		child.on('error', (error) => {
			clearTimeout(limit);
			reject(error);
		});
		child.on('exit', (code) => {
			clearTimeout(limit);
			resolve(code === 0);
		});
	});
}

/**
 * Observes one check.
 * @param {{command: string, args: string[], shell: boolean}} program What the check runs.
 * @param {object} options
 * @param {string} options.root Folder it starts in.
 * @param {string[]} options.roots Folders that hold the repository's files.
 * @param {number} options.timeoutMs Most time it may take.
 * @returns {Promise<{passed: boolean, isWhole: boolean, files: string[]}>} `isWhole` says
 *   that every program was seen.
 */
async function observe(program, { root, roots, timeoutMs }) {
	const options = { cwd: root, timeoutMs };
	if (process.platform === 'linux') {
		const files = await inFolder(async (folder) => {
			const trace = path.join(folder, 'trace');
			const args = [...TRACE, trace, program.command, ...program.args];
			const passed = await endsWell({ command: 'strace', args, shell: false }, options).catch(
				(error) => {
					throw new Error('strace is needed to observe the checks on Linux.', { cause: error });
				}
			);
			if (!passed) return null;
			return filesRead(readline.createInterface({ input: fs.createReadStream(trace) }), roots);
		});
		if (files !== null) return { passed: true, isWhole: true, files };
	}
	return inFolder(async (folder) => {
		const env = watchedEnvironment(folder, roots);
		const passed = await endsWell(program, { ...options, env });
		return { passed, isWhole: false, files: watchedReads(folder) };
	});
}

module.exports = { observe };
