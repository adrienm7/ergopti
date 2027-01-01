// tools/mutation/in-memory/pool.cjs

/**
 * ==============================================================================
 * MODULE: Shared Processes of the In-Memory Judge
 * DESCRIPTION:
 * Starts the worker processes, hands them questions, and starts another one when
 * a mutant hangs or ends the one it was given to.
 *
 * FEATURES & RATIONALE:
 * 1. A process that dies or hangs is an answer with a doubt, never a kill: the
 *    test it was on is named, and the judge asks again in a new process.
 * 2. Pages pile up in a process: past a size it is replaced.
 * ==============================================================================
 */

'use strict';

const { fork } = require('node:child_process');
const path = require('node:path');

const WORKER = path.join(__dirname, 'worker.cjs');
const HEAP_MB = 2200;
const REPLACED_BYTES = 1.2e9;
const MIN_LIMIT_MS = 12000;
const LIMIT_FACTOR = 4;

// The end of a child is heard as « close »: « exit » may be told before its last messages.
function start(spec) {
	return fork(WORKER, [], {
		cwd: spec.root,
		execArgv: [`--max-old-space-size=${HEAP_MB}`],
		env: { ...process.env, ERGOPTI_IN_MEMORY_SPEC: JSON.stringify(spec) },
		stdio: ['ignore', 'ignore', 'inherit', 'ipc']
	});
}

/** Ends a child whose end is no longer news. */
function stop(child) {
	child.removeAllListeners();
	child.kill('SIGKILL');
}

/**
 * What each case of a test file executes of a source.
 * @param {{root: string, file: string}} source
 * @param {string} test Repository-relative test file.
 * @returns {Promise<{traced: string, ms: number, red: string, ranges: number[][]}[]>}
 */
function trace(source, test) {
	return new Promise((resolve, reject) => {
		const child = start({ ...source, tests: [test], trace: true });
		const rows = [];
		child.on('message', (message) => {
			if (!message.done) return rows.push(message);
			stop(child);
			resolve(rows);
		});
		child.once('close', (code) => reject(new Error(`${test}: its trace ended with ${code}`)));
	});
}

/** One worker, its process replaced when needed. */
class Worker {
	/**
	 * @param {object} spec What worker.cjs is told.
	 * @param {function(string): number} timeOf The traced time of a case, in ms.
	 */
	constructor(spec, timeOf) {
		this.spec = spec;
		this.timeOf = timeOf;
	}

	async open() {
		this.child = start(this.spec);
		await new Promise((resolve, reject) => {
			this.child.once('message', resolve);
			this.child.once('close', (code) => reject(new Error(`a worker ended with ${code}`)));
		});
		this.child.removeAllListeners();
	}

	close() {
		stop(this.child);
	}

	/**
	 * Runs cases on a text.
	 * @param {{text: string, ids: string[], all?: boolean}} question `all`: every red case, not the first.
	 * @returns {Promise<{red: string[], sure: boolean, ended: string|null}>} `ended`: the case the process hung or died on.
	 */
	async ask(question) {
		const answer = await this.wait(question);
		if (answer.ended || answer.rss > REPLACED_BYTES) {
			this.close();
			await this.open();
		}
		return answer;
	}

	wait(question) {
		return new Promise((resolve) => {
			let timer;
			let running = question.ids[0];
			const end = (answer) => {
				clearTimeout(timer);
				this.child.removeAllListeners();
				resolve({ ended: null, ...answer });
			};
			const lost = () => end({ red: [running], sure: false, ended: running });
			this.child.on('message', (message) => {
				if (!message.start) return end(message);
				running = message.start;
				clearTimeout(timer);
				timer = setTimeout(lost, Math.max(MIN_LIMIT_MS, this.timeOf(running) * LIMIT_FACTOR));
			});
			this.child.once('close', lost);
			this.child.send(question);
		});
	}
}

module.exports = { Worker, trace };
