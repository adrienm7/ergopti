// packages/layout/keyviz/tests/web/unit/mutation_press.test.js

/**
 * The press guard: a task asked for while a key is pressed runs once, after
 * the click that ends the press; any other time it runs at once.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pressGuard } from '../../../src/web/press.js';
import { openPage, send, settled } from './mutation_dom.js';

/** A guarded board in a page, and what its tasks did. */
function guarded(t) {
	const document = openPage(t);
	const board = document.createElement('div');
	document.body.append(board);
	const done = [];
	const guard = pressGuard(board);
	const run = (name) => guard.run(() => done.push(name));
	return { document, board, guard, run, done };
}

test('without a press, a task runs at once', (t) => {
	const { run, done } = guarded(t);
	run('a');
	assert.deepEqual(done, ['a']);
});

for (const end of ['pointerup', 'pointercancel'])
	test(`during a press the last task waits for the turn after ${end}`, async (t) => {
		const { document, board, run, done } = guarded(t);
		send(board, 'pointerdown');
		run('first');
		run('last');
		await settled();
		assert.deepEqual(done, [], 'the key is still held');
		send(document, end);
		assert.deepEqual(done, [], 'the click has not come yet');
		await settled();
		assert.deepEqual(done, ['last']);
		run('after');
		assert.deepEqual(done, ['last', 'after'], 'the press is over');
		send(board, 'pointerdown');
		send(document, end);
		await settled();
		assert.deepEqual(done, ['last', 'after'], 'a task runs once');
	});

test('a release that ends no press of the board does not end the next one', async (t) => {
	const { document, board, run, done } = guarded(t);
	send(document, 'pointerup');
	send(board, 'pointerdown');
	await settled();
	run('a');
	assert.deepEqual(done, []);
});

test('a stopped guard drops its task and listens to nothing', async (t) => {
	const { document, board, guard, run, done } = guarded(t);
	assert.deepEqual([board.listeners.length, document.listeners.length], [1, 2]);
	send(board, 'pointerdown');
	run('a');
	send(document, 'pointerup');
	guard.stop();
	await settled();
	assert.deepEqual(done, []);
	assert.deepEqual([board.listeners.length, document.listeners.length], [0, 0]);
});
