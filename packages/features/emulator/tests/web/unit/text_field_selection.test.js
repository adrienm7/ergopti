// packages/features/emulator/tests/web/unit/text_field_selection.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Text Field Selection Exit Test
 * DESCRIPTION:
 * A bare Left or Right over a selection puts the caret at the edge it points
 * to, as every text field does. It used to move from the selection's moving
 * end, one character too far.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { applyOps } from '../../../src/web/index.js';

/** The state after an arrow over « bc » selected in « abcd ». */
function leave(key, anchor) {
	const state = { value: 'abcd', start: 1, end: 3, anchor };
	return applyOps(state, [{ op: 'key', key, mods: [] }]).state;
}

const caret = (at) => ({ value: 'abcd', start: at, end: at, anchor: at });

test('Left leaves a selection at its start, whichever way it was made', () => {
	assert.deepEqual(leave('ArrowLeft', 1), caret(1));
	assert.deepEqual(leave('ArrowLeft', 3), caret(1));
});

test('Right leaves a selection at its end, whichever way it was made', () => {
	assert.deepEqual(leave('ArrowRight', 1), caret(3));
	assert.deepEqual(leave('ArrowRight', 3), caret(3));
});
