// tools/test/support/sharded-tests.cjs

/**
 * ==============================================================================
 * MODULE: Sharded Test Runner
 * DESCRIPTION:
 * Runs the tests one file declares in several processes, for a check whose
 * tests each build a world of their own and together take minutes.
 *
 * FEATURES & RATIONALE:
 * 1. Every process reads the whole file and runs the tests dealt to it by
 *    their place, so nothing depends on how the file is written.
 * 2. Nothing is lost: each process reports how many tests it passed, and the
 *    check fails unless they add up to the tests declared.
 * 3. The event loop turns after each test: Node frees a VM context only then,
 *    and pages held together grew one check's heap to 4 GB.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { fork } = require('node:child_process');
const os = require('node:os');

// More processes than this only starve the suite's other checks.
const MAX_SHARDS = 3;
const SHARD_FLAG = '--shard=';

/** Runs one shard of a file in a process of its own and resolves to the tests it passed. */
function startShard(file, shard) {
	return new Promise((resolve, reject) => {
		const child = fork(file, [`${SHARD_FLAG}${shard}`]);
		let passed = 0;
		child.on('message', (count) => (passed = count));
		child.on('error', reject);
		child.on('exit', (code, signal) =>
			code === 0 ? resolve(passed) : reject(new Error(`shard ${shard} ended: ${signal ?? code}`))
		);
	});
}

/**
 * Creates the declarations and the runner of a test file.
 * @param {string} file - The file's own path (__filename).
 * @returns {{test: function(string, function): void, assertQueued: function(number, string): void, run: function(): Promise<void>}}
 *   test declares; assertQueued checks how many tests are declared so far; run
 *   is called once, at the end of the file.
 */
function createShardedTests(file) {
	const shards = Math.min(MAX_SHARDS, os.availableParallelism());
	const queue = [];

	async function runShard(shard) {
		let passed = 0;
		for (const { name, callback } of queue.filter((_, index) => index % shards === shard)) {
			callback();
			passed++;
			console.log(`ok ${name}`);
			await new Promise(setImmediate);
		}
		process.send(passed);
	}

	async function run() {
		const flag = process.argv.find((argument) => argument.startsWith(SHARD_FLAG));
		if (flag) return runShard(Number(flag.slice(SHARD_FLAG.length)));
		const counts = await Promise.all(
			Array.from({ length: shards }, (_, shard) => startShard(file, shard))
		);
		const passed = counts.reduce((sum, count) => sum + count, 0);
		assert.equal(passed, queue.length, 'every declared test must run');
		console.log(`${passed} passed, 0 failed.`);
	}

	return {
		test: (name, callback) => queue.push({ name, callback }),
		assertQueued: (count, message) => assert.equal(queue.length, count, message),
		run
	};
}

module.exports = { createShardedTests };
