// tools/test/ui-pages/scripts/page-turn-behaviour.test.cjs

/**
 * ==============================================================================
 * MODULE: Page Turns Behaviour
 * DESCRIPTION:
 * Exact behavior of common/ui/page_turn.js: the slices a run is cut into,
 * the turn between two of them and the refusals.
 *
 * FEATURES & RATIONALE:
 * 1. The clock advances only when work is done and the channel is a recorder,
 *    so the slices are exact.
 * 2. A promise that never settles would let Node exit cleanly, so the exit
 *    fails unless every test ran to its end.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');

const SOURCE = path.join(shared('ui'), 'page_turn.js');

const tests = [];
const test = (name, fn) => tests.push([name, fn]);

/** Loads the module with its own clock, channel and log. */
function load() {
	const log = [];
	let clock = 0;
	class Channel {
		constructor() {
			const port1 = { onmessage: null, close: () => log.push('close') };
			this.port1 = port1;
			this.port2 = {
				postMessage: (message) => {
					log.push(`post ${message}`);
					setImmediate(() => port1.onmessage({ data: message }));
				}
			};
		}
	}
	const context = vm.createContext(
		withMutant({ MessageChannel: Channel, performance: { now: () => clock } })
	);
	vm.runInContext(fs.readFileSync(SOURCE, 'utf8'), context, { filename: SOURCE });
	const work = (cost) => (i) => {
		log.push(i);
		clock += cost;
		if (log.length > 100) throw new Error('runaway work');
	};
	const wanted =
		(answer = true) =>
		() => {
			log.push('wanted');
			if (log.length > 100) throw new Error('runaway turns');
			return answer;
		};
	return { api: context.ERGOPTI_PAGE_TURN, log, work, wanted };
}

const TURN = ['post null', 'close', 'wanted'];

test('the module exports a frozen 16 ms slice', () => {
	const { api } = load();
	assert.equal(api.SLICE_MS, 16);
	assert.equal(Object.isFrozen(api), true);
	assert.deepEqual(Object.keys(api).sort(), [
		'SLICE_MS',
		'atOnce',
		'held',
		'inSlices',
		'inTurns',
		'nextTask'
	]);
});

test('the next task comes by a message, and the port is closed', async () => {
	const { api, log } = load();
	let done = false;
	const turn = api.nextTask().then(() => (done = true));
	await Promise.resolve();
	assert.equal(done, false);
	assert.deepEqual(log, ['post null']);
	await turn;
	assert.deepEqual(log, ['post null', 'close']);
});

/** Work of three steps that notes each one. */
function* threeSteps(log) {
	log.push('one');
	yield;
	log.push('two');
	yield;
	log.push('three');
	return 'whole';
}

test('steps run at once give their result with no turn', () => {
	const { api, log } = load();
	assert.equal(api.atOnce(threeSteps(log)), 'whole');
	assert.deepEqual(log, ['one', 'two', 'three']);
});

test('steps run in turns give the page one between two of them', async () => {
	const { api, log } = load();
	const run = api.inTurns(threeSteps(log));
	assert.deepEqual(log, ['one', 'post null']);
	assert.equal(await run, 'whole');
	assert.deepEqual(log, ['one', 'post null', 'close', 'two', 'post null', 'close', 'three']);
});

test('an event held while the page opens is heard once, when it is whole', () => {
	const { api, log } = load();
	const early = api.held(() => log.push('heard'));
	early.hear();
	early.hear();
	assert.deepEqual(log, []);
	assert.equal(early.release(), true);
	assert.deepEqual(log, ['heard']);
	early.hear();
	assert.deepEqual(log, ['heard', 'heard']);
	const late = api.held(() => log.push('late'));
	assert.equal(late.release(), false);
	assert.deepEqual(log, ['heard', 'heard']);
});

test('a slice ends when 16 ms have passed', async () => {
	const { api, log, work, wanted } = load();
	assert.equal(await api.inSlices(5, work(8), { wanted: wanted() }), true);
	assert.deepEqual(log, [0, 1, ...TURN, 2, 3, ...TURN, 4]);
});

test('a slice goes on while under 16 ms', async () => {
	const { api, log, work, wanted } = load();
	assert.equal(await api.inSlices(3, work(7.5), { wanted: wanted() }), true);
	assert.deepEqual(log, [0, 1, 2]);
});

test('a slice always does one item, and the last one takes no turn', async () => {
	const { api, log, work, wanted } = load();
	assert.equal(await api.inSlices(2, work(100), { wanted: wanted() }), true);
	assert.deepEqual(log, [0, ...TURN, 1]);
});

test('work no longer wanted stops after the turn', async () => {
	const { api, log, work, wanted } = load();
	assert.equal(await api.inSlices(4, work(100), { wanted: wanted(false) }), false);
	assert.deepEqual(log, [0, ...TURN]);
});

test('from is the first item left to do', async () => {
	for (const [from, done] of [
		[undefined, [0, 1, 2]],
		[0, [0, 1, 2]],
		[2, [2]],
		[3, []],
		[4, []]
	]) {
		const { api, log, work, wanted } = load();
		assert.equal(await api.inSlices(3, work(1), { from, wanted: wanted() }), true);
		assert.deepEqual(log, done, String(from));
	}
});

test('no item is no work and no turn', async () => {
	const { api, log, work, wanted } = load();
	assert.equal(await api.inSlices(0, work(1), { wanted: wanted() }), true);
	assert.deepEqual(log, []);
});

test('the error of an item ends the run', async () => {
	const { api, wanted } = load();
	const seen = [];
	await assert.rejects(
		api.inSlices(
			3,
			(i) => {
				seen.push(i);
				throw new Error('boom');
			},
			{ wanted: wanted() }
		),
		/boom/
	);
	assert.deepEqual(seen, [0]);
});

test('a count, work and wanted are required', async () => {
	const { api, log, work, wanted } = load();
	for (const count of [-1, 1.5, '3', NaN, undefined])
		await assert.rejects(api.inSlices(count, work(1), { wanted: wanted() }), {
			name: 'TypeError',
			message: `page_turn: ${count} is not a number of items`
		});
	const needs = { name: 'TypeError', message: 'page_turn: sliced work needs work() and wanted()' };
	await assert.rejects(api.inSlices(1, 'work', { wanted: wanted() }), needs);
	await assert.rejects(api.inSlices(1, work(1)), needs);
	await assert.rejects(api.inSlices(1, work(1), {}), needs);
	await assert.rejects(api.inSlices(1, work(1), { wanted: true }), needs);
	assert.deepEqual(log, []);
});

let finished = false;
process.on('exit', (code) => {
	if (!finished && code === 0) {
		console.error('FAIL page-turn-behaviour: a promise never settled');
		process.exitCode = 1;
	}
});

(async () => {
	let failed = 0;
	for (const [name, fn] of tests) {
		try {
			await fn();
			console.log(`ok - ${name}`);
		} catch (error) {
			failed += 1;
			console.error(`not ok - ${name}\n${error.stack}`);
		}
	}
	finished = true;
	if (failed) {
		console.error(`FAIL page-turn-behaviour (${failed} of ${tests.length})`);
		process.exit(1);
	}
	console.log(`PASS page-turn-behaviour (${tests.length} tests)`);
})();
