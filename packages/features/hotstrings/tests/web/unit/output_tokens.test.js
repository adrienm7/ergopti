// packages/features/hotstrings/tests/web/unit/output_tokens.test.js

/**
 * The browser port of the drivers' output grammar replays the drivers' own
 * corpus, output_token_vectors.json, with the vocabulary the projection ships,
 * and hands @ergopti/hotstrings-web text whose braces stay literal.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseOutput, toMatcherOutput } from '../../../src/web/index.js';
import { importHotstringsWeb, readCatalogueFile, readCorpus } from './repo.js';

const VOCABULARY = readCatalogueFile('index.json').outputVocabulary;
const CORPUS = readCorpus('output_token_vectors.json');

test('the corpus has vectors', () => {
	assert.ok(Array.isArray(CORPUS.vectors) && CORPUS.vectors.length > 0);
});

for (const vector of CORPUS.vectors) {
	test(`output_token_vectors ${vector.id}`, () => {
		const parsed = parseOutput(vector.output, VOCABULARY);
		assert.deepEqual(parsed.tokens, vector.tokens);
		assert.equal(parsed.text, vector.text);
		assert.equal(parsed.hasKeys, vector.has_keys);
	});
}

test('a text-only output reaches hotstrings-web as the text the drivers type', async () => {
	const { expandOutput } = await importHotstringsWeb('placeholders');
	for (const vector of CORPUS.vectors.filter((v) => !v.has_keys)) {
		const { text, cursor } = expandOutput(toMatcherOutput(vector.output, VOCABULARY), {});
		assert.equal(text, vector.text, vector.id);
		// No catalogue output places the caret: a {cursor} written in the TOML is literal text there.
		assert.equal(cursor, null, vector.id);
	}
});

test('an output that presses a key is refused, not typed as text', () => {
	const pressing = CORPUS.vectors.find((v) => v.has_keys);
	assert.throws(() => toMatcherOutput(pressing.output, VOCABULARY), RangeError);
});

test('a wrong vocabulary or a non-string output fails fast', () => {
	assert.throws(() => parseOutput('a', {}), TypeError);
	assert.throws(() => parseOutput('a', { maxRepeat: 1, keys: [[]] }), TypeError);
	assert.throws(() => parseOutput(1, VOCABULARY), TypeError);
});
