// packages/analysis/analyzer/tests/common/unit/analysers/carpalx_right_thumb.test.cjs

/**
 * ==============================================================================
 * MODULE: Carpalx And A Letter On The Right Thumb
 * DESCRIPTION:
 * carpalx penalises a hand and follows the hands of a triad. Its own finger map
 * puts no letter on a thumb; under the user's fingering one may be, and it is
 * then typed by the hand that thumb is on.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: carpalx_right_thumb');
const RIGHT_PENALTY = 7;
// Only a penalty for the right hand weighs, once per triad (k2 is 0).
const { scores } = loadAnalysis({
	change({ analysers }) {
		const { model } = analysers.carpalx;
		model.hand_penalty = { left: 0, right: RIGHT_PENALTY };
		model.weights = { hand: 1, row: 0, finger: 0 };
		Object.assign(model.k, { kb: 0, kp: 1, ks: 0, k1: 1, k2: 0, k3: 0 });
	}
});
const LAYOUT = {
	id: 't',
	rows: {
		KeyQ: ['q', null, null, null],
		KeyS: ['s', null, null, null],
		KeyD: ['d', null, null, null]
	}
};
// carpalx drops a triad seen fewer than ten times.
const SEEN = 10;
const TABLE = {
	chars: { q: SEEN, s: SEEN, d: SEEN },
	bigrams: { qs: SEEN, sd: SEEN },
	trigrams: { qsd: SEEN }
};

/** The penalty of the triad « qsd » when the user types Q with this finger. */
const penaltyWith = (finger) =>
	scores.score('carpalx', LAYOUT, TABLE, {
		fingering: 'custom',
		profile: { fingers: { KeyQ: finger } }
	}).parts.penalty;

check('a letter on the right thumb is penalised as the right hand is', () => {
	assert.equal(penaltyWith('ri'), RIGHT_PENALTY);
	assert.equal(penaltyWith('rt'), RIGHT_PENALTY);
});

check('a letter on the left thumb is typed by the left hand', () => {
	assert.equal(penaltyWith('li'), 0);
	assert.equal(penaltyWith('lt'), 0);
});
