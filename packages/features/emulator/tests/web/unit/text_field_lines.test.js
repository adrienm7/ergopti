// packages/features/emulator/tests/web/unit/text_field_lines.test.js

/**
 * ==============================================================================
 * MODULE: Emulator Text Field Empty First Line Test
 * DESCRIPTION:
 * A text that begins with an empty line: lastIndexOf('\n', -1) searches from
 * index 0, so the start of that line was read as the start of the next one.
 * Home moved the caret down a line and Up from the second line went nowhere.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import { applyOps } from '../../../src/web/index.js';

const caretAfter = (at, key) =>
	applyOps({ value: '\nabc', start: at, end: at }, [{ op: 'key', key, mods: [] }]).state.start;

test('Home on an empty first line stays on it', () => {
	assert.equal(caretAfter(0, 'Home'), 0);
});

test('Up reaches an empty first line, and stays on it', () => {
	assert.equal(caretAfter(1, 'ArrowUp'), 0);
	assert.equal(caretAfter(3, 'ArrowUp'), 0);
	assert.equal(caretAfter(0, 'ArrowUp'), 0);
});
