// tools/test/mutation/tools/mutation-in-memory/last-message.test.js

/**
 * ==============================================================================
 * MODULE: The Last Message of a Child Process
 * DESCRIPTION:
 * Node may tell that a child ended before it reads what the child sent last, when
 * the host is busy or several end together. A test run in shards then lost a count,
 * and a hung or dead case of the in-memory measure was taken for the one before it.
 *
 * FEATURES & RATIONALE:
 * 1. That order comes once in hundreds of runs, so a double plays it each time:
 *    the end, the last message, then « close », which Node keeps for last.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import { EventEmitter } from 'node:events';
import { createRequire } from 'node:module';
import test from 'node:test';

const require = createRequire(import.meta.url);
const SHARDED = '../../../support/sharded-tests.cjs';
const POOL = '../../../../mutation/in-memory/pool.cjs';

/** Loads a module whose children are these. */
function withChildren(module, fork) {
	const { fork: real } = childProcess;
	childProcess.fork = fork;
	try {
		delete require.cache[require.resolve(module)];
		return require(module);
	} finally {
		childProcess.fork = real;
	}
}

/** A child that ends at once, its messages read after its end. */
function child(code, ...messages) {
	const process = Object.assign(new EventEmitter(), { kill() {}, send() {} });
	process.end = () => {
		process.emit('exit', code, null);
		for (const message of messages) process.emit('message', message);
		process.emit('close', code, null);
	};
	return process;
}

/** The same, ending by itself once its owner listens. */
function ending(code, ...messages) {
	const process = child(code, ...messages);
	setImmediate(process.end);
	return process;
}

test('the count of a shard is not lost behind its end', async () => {
	let started = 0;
	const { createShardedTests } = withChildren(SHARDED, () => ending(0, started++ === 0 ? 2 : 0));
	const sharded = createShardedTests('unused.cjs');
	sharded.test('one', () => {});
	sharded.test('two', () => {});
	await sharded.run();
	assert.ok(started > 0);
});

test('a shard that failed stays a failure', async () => {
	const { createShardedTests } = withChildren(SHARDED, () => ending(1));
	await assert.rejects(createShardedTests('unused.cjs').run(), /shard \d+ ended: 1/);
});

test('a trace keeps the rows read after its end', async () => {
	const { trace } = withChildren(POOL, () => ending(0, { traced: 'a case' }, { done: true }));
	assert.deepEqual(await trace({ root: '.', file: 'page.js' }, 'page.test.cjs'), [
		{ traced: 'a case' }
	]);
});

test('a case that ends its process is named, not the one before it', async () => {
	const process = child(1, { start: 'second' });
	const { Worker } = withChildren(POOL, () => process);
	const worker = new Worker({ root: '.' }, () => 0);
	const opened = worker.open();
	process.emit('message', { ready: true });
	await opened;
	const answer = worker.wait({ text: '', ids: ['first', 'second'] });
	process.emit('message', { start: 'first' });
	process.end();
	assert.deepEqual(await answer, { ended: 'second', red: ['second'], sure: false });
});
