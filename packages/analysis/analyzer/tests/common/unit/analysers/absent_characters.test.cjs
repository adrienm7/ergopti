// packages/analysis/analyzer/tests/common/unit/analysers/absent_characters.test.cjs

/**
 * ==============================================================================
 * MODULE: Analysers, Characters That Count Nowhere
 * DESCRIPTION:
 * A character the corpus never holds, and the white space around a word, have
 * no count of their own. Neither may be read as another character: not as the
 * last one of the corpus, nor as a letter of the word that names nothing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: absent_characters');
const { engine, scores } = loadAnalysis();
const key = (char) => [char, null, null, null];
const scored = (id, keys, ngrams) =>
	scores.score(
		id,
		{
			id: 'test',
			rows: Object.fromEntries(Object.entries(keys).map(([code, char]) => [code, key(char)]))
		},
		ngrams
	);

check('a key whose character the corpus lacks makes no same-finger pair', () => {
	// « b » above « z » on the left pinky; only « ac » is ever typed, on two
	// other fingers. The corpus holds a, b and c, in that order.
	const ngrams = engine.prepareNgrams({
		chars: { a: 10, b: 10, c: 10 },
		bigrams: { ac: 10 }
	});
	const { parts } = scored('keycraft', { KeyW: 'a', KeyA: 'b', KeyE: 'c', KeyZ: 'z' }, ngrams);
	assert.equal(parts.SFB, 0);
});

check('the name of a letter changes no score', () => {
	// Words of two letters and one letter alone, each far above the threshold.
	const of = (letter) =>
		scored(
			'cyanophage',
			{ KeyQ: 'a', KeyZ: 'b', KeyT: letter },
			engine.ngramsFromText(`ab ${letter} `.repeat(100))
		);
	const named = of('v');
	assert.ok(named.parts.effort > 0);
	for (const letter of ['n', 'u', 'l']) assert.deepEqual(of(letter).parts, named.parts, letter);
});
