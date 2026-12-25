// packages/features/ergotype-engine/tests/common/unit/stats.mutation.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Statistics Mutation Tests
 * DESCRIPTION:
 * The measures of stats.js to the exact value: the clock before, during and
 * after an exercise, which counts each speed reads, the accuracy and the order
 * of the errors. The words per minute are a recorder, so a swapped count shows.
 * The script runs in Node's own context, where a mutation run can reach it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const FILE = path.join(__dirname, '../../../src/common/engine/stats.js');
vm.runInThisContext(fs.readFileSync(FILE, 'utf8'), { filename: FILE });
const stats = globalThis.TYPING_TRAINER_STATS;

/** Names the arguments it receives, in place of the metrics engine's formula. */
const WPM = { computeWpmFromEvents: (chars, ms) => `${chars} in ${ms}` };

/** A snapshot of session.js, with some fields changed. */
function snapshotOf(changes) {
	return {
		startedAt: 1000,
		endedAt: null,
		correct: 30,
		errors: 10,
		keystrokes: 45,
		errorsByChar: new Map(),
		...changes
	};
}

test('a running exercise is measured up to now', () => {
	assert.deepStrictEqual(stats.measure(snapshotOf(), 3500, WPM), {
		elapsedMs: 2500,
		wpm: '30 in 2500',
		raw: '45 in 2500',
		accuracy: 75,
		errors: 10,
		errorsByKey: []
	});
});

test('a finished exercise is measured up to its end, whatever the time', () => {
	assert.equal(stats.measure(snapshotOf({ endedAt: 5000 }), 9000, WPM).elapsedMs, 4000);
});

test('nothing typed: no time, full accuracy', () => {
	const blank = snapshotOf({ startedAt: null, correct: 0, errors: 0, keystrokes: 0 });
	assert.deepStrictEqual(stats.measure(blank, 3500, WPM), {
		elapsedMs: 0,
		wpm: '0 in 0',
		raw: '0 in 0',
		accuracy: 100,
		errors: 0,
		errorsByKey: []
	});
});

test('only wrong keys: no accuracy', () => {
	assert.equal(stats.measure(snapshotOf({ correct: 0 }), 2000, WPM).accuracy, 0);
});

test('a clock that went back measures no time', () => {
	assert.equal(stats.measure(snapshotOf(), 400, WPM).elapsedMs, 0);
});

test('errors are sorted by count, then by character', () => {
	const errorsByChar = new Map([
		['m', 2],
		['z', 1],
		['c', 1],
		['x', 7],
		['a', 1],
		['b', 2],
		['y', 1]
	]);
	const { errorsByKey } = stats.measure(snapshotOf({ errorsByChar }), 2000, WPM);
	assert.deepStrictEqual(errorsByKey, [
		{ char: 'x', count: 7 },
		{ char: 'b', count: 2 },
		{ char: 'm', count: 2 },
		{ char: 'a', count: 1 },
		{ char: 'c', count: 1 },
		{ char: 'y', count: 1 },
		{ char: 'z', count: 1 }
	]);
});

test('the time and the words per minute are required', () => {
	for (const now of [undefined, '3500'])
		assert.throws(() => stats.measure(snapshotOf(), now, WPM), {
			message: 'typing trainer: the measures need the time'
		});
	for (const wpm of [undefined, null, {}, { computeWpmFromEvents: 5 }])
		assert.throws(() => stats.measure(snapshotOf(), 0, wpm), {
			message: 'typing trainer: pass the metrics words per minute (METRICS_WPM)'
		});
});
