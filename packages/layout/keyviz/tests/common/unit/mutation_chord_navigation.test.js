// packages/layout/keyviz/tests/common/unit/mutation_chord_navigation.test.js

/**
 * ==============================================================================
 * MODULE: Chord Hold And Arrow Tests
 * DESCRIPTION:
 * A key held as a chord latches no layer, even a chord of one, and an arrow
 * counts a sideways step twice as much as a step ahead.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { nearestKey } from '../../../src/common/index.js';
import { build, shown, A } from './mutation_view_model_helpers.js';

test('a chord of one legend latches nothing, where the legend alone would', () => {
	const held = (hold) => shown(build({ keys: { [A]: { hold } } }), A).modifier;
	assert.equal(held('shift'), 'shift');
	assert.equal(held(['shift']), null);
});

test('an arrow prefers the key in line to a nearer one set sideways', () => {
	const key = (id, x, y) => ({ id, x, y, w: 1, h: 1 });
	const from = key('from', 0, 0);
	// Scores 3 against 2.7: a sideways step weighing three times would pick « line ».
	const board = [from, key('line', 3, 0), key('aside', 0.5, 1.1)];
	assert.equal(nearestKey(board, from, 'right').id, 'aside');
});
