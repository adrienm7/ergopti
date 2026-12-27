// tools/test/test-mutation-tap-hold-s-chords.cjs

/**
 * ==============================================================================
 * MODULE: Browser Tap-Hold Chords
 * DESCRIPTION:
 * When an undecided typing key counts as used in a chord: the mask of its lone
 * Alt and its second tap, including after the page lost a key's release (focus
 * moved) and the same key goes down again, and which taps are asked about.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { engineOf, play } = require('./lib/mutation-tap-hold-engine.cjs');

const BINDINGS = { space: { hold: 'alt' }, enter: { hold: 'ctrl' } };

// Enter is taken as itself under Shift and its release never arrives.
const LOST_ENTER = '+left_shift@0 +enter@1 -left_shift@2';

test('a lone Alt hold taken by time is masked before its release', async () => {
	const engine = await engineOf(BINDINGS);
	assert.equal(play(engine, '+space@0 ?@300'), '+left_alt');
	assert.equal(play(engine, '-space@310'), 'mask -left_alt');
});

test('a hold with a key struck under it is a chord, even a key still down', async () => {
	const engine = await engineOf(BINDINGS);
	play(engine, LOST_ENTER);
	assert.equal(play(engine, '+space@10 +enter@20 ?@300'), '+left_alt +enter');
	assert.equal(play(engine, '-space@310'), '-left_alt');
});

test('a roll decided as a tap types once', async () => {
	const engine = await engineOf(BINDINGS);
	play(engine, LOST_ENTER);
	assert.equal(play(engine, '+space@10 +enter@20 +enter@30'), '+space -space +enter +enter');
	assert.equal(play(engine, '-space@150'), '');
});

test('only a catalogue action is asked whether it is armed', async () => {
	const asked = [];
	const engine = await engineOf(
		{ caps_lock: { hold: 'ctrl' }, tab: { tap: 'some_action', hold: 'alt' } },
		{ tapBlocked: (action) => (asked.push(action), false) }
	);
	play(engine, '+caps_lock@0 -caps_lock@100 +tab@200 -tab@300');
	assert.deepEqual(asked, ['some_action']);
});
