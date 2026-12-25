// packages/analysis/analyzer/tests/common/unit/reports/ties_and_thumbs.test.cjs

/**
 * ==============================================================================
 * MODULE: Reports, Rows As Busy And Keys Given To A Thumb
 * DESCRIPTION:
 * Rows typed as often are listed in the alphabet's order, whichever came first,
 * and an outer key that a profile gives to a thumb costs no outer column.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('reports: ties_and_thumbs');
const { engine } = loadAnalysis();
const key = (char) => [char, null, null, null];
const LETTERS = { id: 'letters', rows: { KeyA: key('a'), KeyS: key('s'), KeyD: key('d') } };

check('words as frequent are listed in the order of the alphabet', () => {
	const listed = (words) =>
		engine.wordsWithKeys(LETTERS, words, ['KeyA', 'KeyS']).words.map(({ word }) => word);
	const sorted = ['as', 'das', 'sas'];
	assert.deepEqual(listed(sorted.map((word) => [word, 1])), sorted);
	assert.deepEqual(listed(sorted.toReversed().map((word) => [word, 1])), sorted);
});

check('characters typed as often are listed in the order of the alphabet', () => {
	const way = (code) => ({ kind: 'direct', steps: [[code, 'base']], count: 1 });
	const listed = (chars) => {
		const paths = Object.fromEntries(chars.map((char) => [char, [way('KeyS'), way('KeyD')]]));
		return engine.typingRows({ typing: { paths, chords: {} } }, LETTERS).map(({ char }) => char);
	};
	assert.deepEqual(listed(['a', 'b', 'c']), ['a', 'b', 'c']);
	assert.deepEqual(listed(['c', 'b', 'a']), ['a', 'b', 'c']);
});

check('an outer key pressed by a thumb costs no outer column', () => {
	const layout = { id: 'outer', rows: { Backslash: key('x'), KeyA: key('a') } };
	const outerColumn = (fingers) => {
		const { metrics, keys } = engine.measure(layout, engine.ngramsFromText('axax'), {
			profile: { fingers }
		});
		return [metrics.outer_column, keys.Backslash.cost.outer_column];
	};
	// Half of the presses are on the outer key, until a thumb takes it.
	assert.deepEqual(outerColumn({}), [50, 50]);
	for (const thumb of ['lt', 'rt']) assert.deepEqual(outerColumn({ Backslash: thumb }), [0, 0]);
});
