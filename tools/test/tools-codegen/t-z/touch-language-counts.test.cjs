// tools/test/tools-codegen/t-z/touch-language-counts.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters And Words To Arrange Behavior
 * DESCRIPTION:
 * language-counts.cjs mixes the corpora of the languages and reads the words of the
 * dictionaries. Small corpora and dictionaries are written here, so that each share
 * is worked out by hand.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { load } = require('../helpers/memory-sandbox.cjs');

const corpus = (id, trigrams) => [
	repoPaths.abs('analyzer', '_generated', `corpus_${id}.js`),
	`const LAYOUT_ANALYSIS_CORPORA = ${JSON.stringify({ [id]: { trigrams } })};`
];
const dictionary = (folder, text) => [
	repoPaths.abs('dictionary.package', 'catalog', 'languages', folder, 'context.txt'),
	text
];
const HEAD = '# Words in context.\n# @words: how often\n# @pairs: what follows\n';
const files = Object.fromEntries([
	corpus('fr_tatoeba_all', { abc: 6, ABC: 2, 'a b': 2, 'a€b': 50, ab: 7, abcd: 7 }),
	corpus('fr_88milsms_chat', { 'b’a': 1, bʼa: 1, 'b‘a': 1, "b'a": 1, "'’'": 4 }),
	corpus('en_tatoeba_all', { cab: 5 }),
	corpus('en_taskmaster_chat', { bca: 3, cab: 1 }),
	dictionary('french', `${HEAD}@words\n70:le été\n60:l'eau\n@pairs\n70:rien\n`),
	dictionary('english', `${HEAD}@words\n50:the\n40:of\n@pairs of words\n`)
]);
const { trigrams, words } = load('touch-keyboard/language-counts.cjs', { files }).exports;

const KNOWN = new Set([..."abc '"]);
function matches(found, expected) {
	assert.deepEqual(
		found.map(([text]) => text),
		expected.map(([text]) => text)
	);
	for (const [i, [text, share]] of expected.entries())
		assert.ok(Math.abs(found[i][1] - share) < 1e-12, `${text}: ${found[i][1]} for ${share}`);
}

test('each corpus of a language weighs the same, whatever its size', () => {
	matches(trigrams(['fr'], KNOWN), [
		['abc', 0.5 * 0.8],
		// Of the same share, in the order of the characters.
		["'''", 0.5 * 0.5],
		["b'a", 0.5 * 0.5],
		['a b', 0.5 * 0.2]
	]);
});

test('each language weighs the same, and what both write is added', () => {
	matches(trigrams(['fr', 'en'], KNOWN), [
		['cab', 0.25 * 1 + 0.25 * 0.25],
		['abc', 0.25 * 0.8],
		['bca', 0.25 * 0.75],
		["'''", 0.25 * 0.5],
		["b'a", 0.25 * 0.5],
		['a b', 0.25 * 0.2]
	]);
});

test('three characters with one the board has not are left out', () => {
	matches(trigrams(['fr'], new Set('abc')), [['abc', 0.5]]);
});

test('equal shares are in the order of the characters', () => {
	const equal = { bbb: 1, aaa: 1, ccc: 2, cab: 1, abc: 1 };
	const mixed = load('touch-keyboard/language-counts.cjs', {
		files: Object.fromEntries([corpus('fr_tatoeba_all', equal), corpus('fr_88milsms_chat', equal)])
	}).exports;
	assert.deepEqual(
		mixed.trigrams(['fr'], KNOWN).map(([text]) => text),
		['ccc', 'aaa', 'abc', 'bbb', 'cab']
	);
});

test('ten points more in the dictionary are ten times as many words', () => {
	matches(words('fr'), [
		['le', 10 / 21],
		['été', 10 / 21],
		["l'eau", 1 / 21]
	]);
	matches(words('en'), [
		['the', 10 / 11],
		['of', 1 / 11]
	]);
});
