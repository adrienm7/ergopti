// packages/features/touch-keyboard/tests/common/unit/glide_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Glide Vectors
 * DESCRIPTION:
 * Checks glide_vectors.json, which the Android suite replays on Glide.java and
 * the shared core will replay too: each case can only be answered as written.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const vectors = require('./glide_vectors.json');

test('every key is one letter at one place, every word has a score', () => {
	for (const [letter, place] of Object.entries(vectors.keys)) {
		assert.equal([...letter].length, 1, letter);
		assert.ok(place.length === 2 && place.every(Number.isFinite), letter);
	}
	for (const [word, score] of Object.entries(vectors.words))
		assert.ok(Number.isInteger(score) && score > 0 && score < 128, word);
	assert.ok(vectors.tolerance > 0 && vectors.tolerance < 0.1);
});

test('each trace finds known words, the likeliest first, within what it asks', () => {
	assert.ok(vectors.traces.length >= 15);
	for (const { drawn, most, trace, found } of vectors.traces) {
		assert.ok(trace.length >= 2 && trace.every((p) => p.length === 2), drawn);
		assert.ok(found.length > 0 && found.length <= most, drawn);
		for (const [word] of found) assert.ok(word in vectors.words, `${drawn}: ${word}`);
		for (let i = 1; i < found.length; i++) assert.ok(found[i - 1][1] <= found[i][1], drawn);
		assert.equal(new Set(found.map(([word]) => word)).size, found.length, drawn);
	}
	// A word drawn through its own keys is found first.
	for (const { drawn, found } of vectors.traces)
		if (drawn in vectors.words && drawn !== 'ete') assert.equal(found[0][0], drawn, drawn);
});

test('an elision is found with the word it stands before, and only before the letters it may', () => {
	const rules = require('../../../catalog/common/drawn.json');
	const { elisions, words, traces } = vectors.elided;
	const after = (head) =>
		rules.only.find((only) => only.elision === head)?.after ?? rules.afterElision;
	let elided = 0;
	for (const { drawn, found } of traces)
		for (const [text] of found) {
			const [word, head] = text.split('’').reverse();
			assert.ok(word in words, `${drawn}: ${text}`);
			if (head === undefined) continue;
			elided += 1;
			assert.ok(elisions.includes(head) && after(head).includes(word[0]), `${drawn}: ${text}`);
		}
	assert.ok(elided >= 4, 'the cases hold elisions');
	assert.deepEqual(
		traces.map(({ found }) => found[0][0]),
		['c’est', 'j’ai', 'l’homme', 'qu’il', 'code', 'comme']
	);
});
