// tools/test/tools-codegen/h-l/language-counts.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters And Words To Arrange
 * DESCRIPTION:
 * Reads small corpora and a small dictionary: what the boards of the phone are
 * arranged for is a share of what is written, whatever the size of each source.
 *
 * ROOT CAUSE ENCODED:
 * The scores of the dictionary are ten times a logarithm. Read as weights they make
 * « the » worth a few rare words, and the letters are then shared for nobody.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const test = require('node:test');

const repoPaths = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');

const SCRIPT = path.join('touch-keyboard', 'language-counts.cjs');
const close = (found, wanted) => {
	assert.deepEqual(
		found.map(([text]) => text),
		wanted.map(([text]) => text)
	);
	found.forEach(([text, share], i) =>
		assert.ok(Math.abs(share - wanted[i][1]) < 1e-12, `${text}: ${share}, not ${wanted[i][1]}`)
	);
};

test('each word weighs its share of what is written', () => {
	const file = repoPaths.abs('dictionary.package', 'catalog/languages/french/context.txt');
	const text =
		'@version\n1\n@words\n40:de la\n30:mot\n20:\u00e9t\u00e9 no\u00ebl\n@pairs\n9:de la\n';
	const { exports } = load(SCRIPT, { files: { [file]: text } });
	// 10 to the power of 4, 3 and 2: 20,000 for the first two, 1,000, then 200.
	close(exports.words('fr'), [
		['de', 10000 / 21200],
		['la', 10000 / 21200],
		['mot', 1000 / 21200],
		['\u00e9t\u00e9', 100 / 21200],
		['no\u00ebl', 100 / 21200]
	]);
});

test('two corpora of one language count the same, however long they are', () => {
	const corpus = (id, trigrams) => [
		repoPaths.abs('analyzer', '_generated', `corpus_${id}.js`),
		`var LAYOUT_ANALYSIS_CORPORA = { ${id}: { trigrams: ${JSON.stringify(trigrams)} } };`
	];
	const files = Object.fromEntries([
		corpus('fr_tatoeba_all', { 'L\u2019a': 300, "l'a": 100, bab: 400, 'b\u00e7a': 999 }),
		corpus('fr_88milsms_chat', { bab: 1, aba: 1, ab: 50 })
	]);
	const { exports } = load(SCRIPT, { files });
	close(exports.trigrams(['fr'], new Set("abl'")), [
		['bab', 0.5],
		['aba', 0.25],
		["l'a", 0.25]
	]);
});
