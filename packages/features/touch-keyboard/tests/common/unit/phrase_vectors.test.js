// packages/features/touch-keyboard/tests/common/unit/phrase_vectors.test.js

/**
 * ==============================================================================
 * MODULE: Shared Repeated Phrase Vectors
 * DESCRIPTION:
 * Checks phrase_vectors.json, which the suites of the phones replay: each case is
 * within the limits of phrases.json, and none that counts holds a digit or an
 * address.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const rules = require('../../../catalog/common/phrases.json');
const vectors = require('./phrase_vectors.json');

const letters = (text) => [...text].filter((sign) => /\p{L}/u.test(sign)).length;

test('a phrase that counts ends its text, within the limits and without a digit or an address', () => {
	let counted = 0;
	for (const { text, phrase, same } of vectors.phrases) {
		if (phrase === null) continue;
		counted += 1;
		assert.ok(text.trimEnd().endsWith(phrase), text);
		assert.ok(phrase.length <= rules.longest && letters(phrase) >= rules.letters, text);
		assert.ok(phrase.split(/\s+/).length >= rules.words, text);
		assert.doesNotMatch(phrase, /\d/, text);
		assert.ok(!rules.refused.some((sign) => phrase.includes(sign)), text);
		assert.equal(same, same.toLowerCase(), text);
	}
	assert.ok(counted >= 5 && counted < vectors.phrases.length, 'both answers have cases');
});

test('nothing is proposed before its number of typings, nor once refused', () => {
	for (const { name, typed, proposed, refuse } of vectors.ledger) {
		for (const rank of proposed) {
			const phrase = typed[rank - 1][1];
			const before = typed.slice(0, rank).filter(([, text]) => text === phrase).length;
			assert.ok(before >= rules.times, `${name}: ${rank}`);
			if (refuse?.phrase === phrase) assert.ok(rank < refuse.before, name);
		}
		const days = typed.map(([day]) => day);
		assert.deepEqual(
			days,
			[...days].sort((a, b) => a - b),
			`${name}: the days follow one another`
		);
	}
	assert.ok(vectors.ledger.some(({ proposed }) => proposed.length > 0));
});
