// packages/analysis/analyzer/tests/common/unit/session/both_ends_move.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, An N-Gram Whose Characters All Move
 * DESCRIPTION:
 * On a layout with a choice of ways, a trial walks again the pairs and triples
 * that hold a moved character. One whose characters all move is walked once: the
 * trial's total stays the one of its layout measured alone.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('session: both_ends_move');
const { engine } = loadAnalysis();
const alone = aloneWith(engine);

/** « x » on both index fingers, « a », « b » and « c » on the given keys. */
const at = (...codes) => ({
	id: 'moving',
	rows: Object.fromEntries(
		[['KeyF', 'x'], ['KeyJ', 'x'], ...codes.map((code, i) => [code, 'abc'[i]])].map(
			([code, char]) => [code, [char, null, null, null]]
		)
	)
});

/** Moves every letter of a table at once and holds the total to a separate measure. */
function movedTogether(ngrams) {
	const letters = Object.keys(ngrams.chars).filter((char) => char !== 'x').length;
	const [from, to] = [at('KeyA', 'KeyD', 'KeyW'), at('KeyD', 'KeyW', 'KeyA')];
	const trial = engine.scoreSession(from, ngrams).trial(to);
	assert.deepEqual([trial.walk, trial.changed], ['context', letters]);
	assertNear(trial.total, alone(to, ngrams), 'total');
	assert.notEqual(Math.round(trial.total), Math.round(alone(from, ngrams)));
}

check('a pair of two moved characters is walked once', () => {
	movedTogether({ chars: { a: 3, b: 3, x: 2 }, bigrams: { ab: 3, ax: 1, xb: 1 } });
});

check('a triple of three moved characters is walked once', () => {
	movedTogether({
		chars: { a: 3, b: 3, c: 3, x: 2 },
		bigrams: { ax: 1, xb: 1 },
		trigrams: { abc: 5, cab: 2, axb: 1 }
	});
});
