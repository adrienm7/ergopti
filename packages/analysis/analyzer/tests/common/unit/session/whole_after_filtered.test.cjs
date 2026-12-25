// packages/analysis/analyzer/tests/common/unit/session/whole_after_filtered.test.cjs

/**
 * ==============================================================================
 * MODULE: Score Session, A Whole Compile After A Plan That Left Ways Out
 * DESCRIPTION:
 * A plan leaves out the ways a dead key closes with the space bar, and the next
 * trial starts from what it left out. A trial whose dead keys chain too deep to
 * compile in part is planned from nothing instead, and still scores its layout.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { aloneWith, assertNear } = require('../lib/analysis_session_oracle.cjs');
const { dead, layoutOf } = require('../lib/analysis_compile_layouts.cjs');

const check = createChecks('session: whole_after_filtered');
const { engine } = loadAnalysis();
const alone = aloneWith(engine);

// The space after the first dead key types « n », which has a key of its own;
// « s » leads from each state of the chain to the one before it in the table.
const TABLE = {
	tilde: { ' ': 'n' },
	c6: { s: 'x' },
	c5: { s: dead('c6') },
	c4: { s: dead('c5') },
	c3: { s: dead('c4') },
	c2: { s: dead('c3') },
	c1: { s: dead('c2') }
};
const at = (keys) =>
	layoutOf({ Space: [' '], KeyJ: ['n'], KeyD: [dead('tilde')], KeyS: ['s'], ...keys }, TABLE);

check('a trial compiled whole after a committed one is scored as its layout alone', () => {
	const ngrams = engine.ngramsFromText('sn ns an xn sa');
	const session = engine.scoreSession(at({ KeyF: ['a'] }), ngrams);
	const moved = session.trial(at({ KeyK: ['a'] }));
	assert.equal(moved.compile, 'incremental');
	moved.commit();
	const chained = at({ KeyK: ['a'], KeyA: [dead('c1')] });
	const trial = session.trial(chained);
	assert.equal(trial.compile, 'whole');
	assertNear(trial.total, alone(chained, ngrams), 'total');
});
