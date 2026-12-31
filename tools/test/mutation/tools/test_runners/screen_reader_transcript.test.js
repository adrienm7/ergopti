// tools/test/mutation/tools/test_runners/screen_reader_transcript.test.js

/**
 * ==============================================================================
 * MODULE: How Long A Screen Reader Is Listened To
 * DESCRIPTION:
 * The exact waits of a transcript on a played clock, what a tapped client still
 * does, and a polled reader that fails, starts again or is stopped while it reads.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import test from 'node:test';
import { load, tool } from '../lib/load-source.js';

/** The module with a clock that runs as fast as it is asked. */
function listening() {
	const slept = [];
	let time = 0;
	const world = load(tool('test', 'screen-reader', 'transcript.cjs'), {
		globals: {
			Date: { now: () => time },
			setTimeout(job, ms) {
				slept.push(ms);
				time += ms;
				world.onSleep?.(time);
				setImmediate(job);
			}
		}
	}).exports;
	return Object.assign(world, { slept, now: () => time });
}

test('a transcript is settled a second and a half after the last words', async () => {
	const world = listening();
	const transcript = world.createTranscript();
	await transcript.quiet();
	assert.equal(world.now(), 0, 'a reader that said nothing is quiet');
	await transcript.quiet({ observe: true });
	assert.equal(world.now(), 1500, 'unless what it still owes is waited for');
	transcript.hear('a');
	await transcript.quiet();
	assert.equal(world.now(), 3000);
});

test('a reader that never stops is given up after twenty seconds', async () => {
	const world = listening();
	const transcript = world.createTranscript();
	transcript.hear('a');
	world.onSleep = () => transcript.hear('a');
	await assert.rejects(transcript.quiet(), {
		message: 'The screen reader kept talking for 20000 ms: it never settled'
	});
	assert.equal(world.now(), 20000);
});

test('a move is given three seconds for its first words, or the wait it asks for', async () => {
	const world = listening();
	const transcript = world.createTranscript();
	assert.deepEqual(await transcript.collect(0), []);
	assert.equal(world.now(), 3000);
	assert.deepEqual(await transcript.collect(0, 4000), []);
	assert.equal(world.now(), 7000);
	transcript.hear('a');
	assert.deepEqual(await transcript.collect(0, 4000), ['a']);
	assert.equal(world.now(), 11000);
	assert.deepEqual(await transcript.collect(0), ['a']);
	assert.equal(world.now(), 11000, 'what was said long ago is not waited for');
	transcript.hear(null);
	assert.equal(transcript.mark(), 1);
});

test('a tapped client still tells its own listeners, and only speech is heard', () => {
	const world = listening();
	class Client extends EventEmitter {}
	const transcript = world.createTranscript();
	world.tapClient(Client, 'speak', transcript);
	const client = new Client();
	const told = [];
	client.on('speak', (...given) => told.push(given));
	assert.equal(client.emit('speak', 'a', 1), true);
	assert.equal(client.emit('cancel', 'b'), false);
	assert.deepEqual([told, transcript.since(0)], [[['a', 1]], ['a']]);
});

const turn = () => new Promise((resolve) => setImmediate(resolve));

test('a polled reader is read every tenth of a second', async () => {
	const world = listening();
	const transcript = world.createTranscript();
	const phrases = ['welcome', 'welcome', null, 'b', 'b'];
	const poll = world.pollSpeech(transcript, async () =>
		phrases.length > 1 ? phrases.shift() : phrases[0]
	);
	await poll.start();
	await assert.rejects(poll.start(), { message: 'The speech poll is already running' });
	for (let count = 0; count < 20; count++) await turn();
	await poll.stop();
	assert.deepEqual(transcript.since(0), ['b']);
	assert.ok(world.slept.length > 3 && world.slept.every((ms) => ms === 100));
	await poll.stop();
});

test('a poll that failed may start again', async () => {
	const world = listening();
	let broken = false;
	const poll = world.pollSpeech(world.createTranscript(), async () => {
		if (broken) throw new Error('no phrase');
		return 'a';
	});
	await poll.start();
	broken = true;
	for (let count = 0; count < 5; count++) await turn();
	assert.throws(() => poll.check(), /could not be read: no phrase/);
	broken = false;
	await poll.start();
	poll.check();
	await poll.stop();
});

test('a stop waits for the read under way', async () => {
	const world = listening();
	const transcript = world.createTranscript();
	let answer;
	let reads = 0;
	const poll = world.pollSpeech(transcript, () =>
		reads++ === 0 ? 'a' : new Promise((resolve) => (answer = resolve))
	);
	await poll.start();
	await turn();
	let stopped = false;
	const stopping = poll.stop().then(() => (stopped = true));
	await turn();
	assert.equal(stopped, false);
	answer('last');
	await stopping;
	assert.deepEqual(transcript.since(0), ['last']);
});
