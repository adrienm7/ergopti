// tools/test/mutation/tools/build/build-word-context-weights.test.js

/**
 * ==============================================================================
 * MODULE: Word Context Weights Mutation Suite
 * DESCRIPTION:
 * An input of negative weight takes occurrences away, and can leave the capital
 * spellings of a word summing to nothing: the word then has no capital use.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import worlds from './lib/word-context-world.cjs';

const { world } = worlds;

test('capital spellings whose weights cancel leave the word in lower case', async (t) => {
	const inputs = [
		{ lines: ['x paris'] },
		{ lines: ['y Paris'] },
		{ lines: ['z PARIS'], weight: -1 }
	];
	const built = await world(t, { inputs, lexicon: ['paris', 'x', 'y', 'z'] }).build();
	assert.deepEqual(Object.keys(built.words).sort(), ['paris', 'x', 'y']);
});
