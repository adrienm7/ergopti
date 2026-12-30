// tests/job_slots.test.cjs

/**
 * ==============================================================================
 * TEST MODULE: Job Slots
 * DESCRIPTION:
 * The slots bound the work of every runner that shares them, serve the longest unit
 * first and come back from a runner that dies.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const {
	ADDRESS_VARIABLE,
	acquireSlot,
	runPool,
	serveSlots,
	startSlotServer
} = require('../src/job_slots.cjs');

test('two pools on one server never run more units than its slots', async () => {
	const server = startSlotServer(2);
	const environment = { [ADDRESS_VARIABLE]: server.address };
	let running = 0;
	let peak = 0;
	const unit = (seconds) => ({
		seconds,
		run: async () => {
			peak = Math.max(peak, ++running);
			await new Promise((resolve) => setTimeout(resolve, 20));
			running--;
			return seconds;
		}
	});
	try {
		const pools = [
			[1, 2, 3],
			[4, 5, 6]
		].map((all) => runPool(all.map(unit), 3, environment));
		assert.deepEqual(
			await Promise.all(pools),
			[
				[1, 2, 3],
				[4, 5, 6]
			],
			'results keep the order given'
		);
		assert.equal(peak, 2);
	} finally {
		server.stop();
	}
});

test('the longest waiting unit is served first', async () => {
	const server = startSlotServer(1);
	const environment = { [ADDRESS_VARIABLE]: server.address };
	try {
		const release = await acquireSlot(1, environment);
		const order = [];
		const waiting = [1, 9, 5].map(async (seconds) => {
			const done = await acquireSlot(seconds, environment);
			order.push(seconds);
			done();
		});
		// Every request must reach the server before the slot is given back.
		await new Promise((resolve) => setTimeout(resolve, 200));
		release();
		await Promise.all(waiting);
		assert.deepEqual(order, [9, 5, 1]);
	} finally {
		server.stop();
	}
});

test('a lost server and a wrong count are errors, no server is no bound', async () => {
	const server = startSlotServer(1);
	server.stop();
	await assert.rejects(acquireSlot(1, { [ADDRESS_VARIABLE]: server.address }), /unreachable/);
	assert.throws(() => serveSlots('unused', 0), /positive slot count/);
	await assert.rejects(runPool([], 0), /positive job count/);
	(await acquireSlot(1, {}))();
});
