// packages/analysis/analyzer/tests/common/unit/scoring/typing_cost.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Analysis Typing Cost Test
 * DESCRIPTION:
 * result.typing.cost is « the points the keystroke metrics take from the score
 * along the path typed, by the default weights » (layout-analysis.md, « Ways of
 * typing »). On a text typed key for key, the score's contributions of those
 * metrics are an independent reading of the same points.
 *
 * WHAT IS CHECKED:
 * 1. Every keystroke metric, with distinct weights and grades, is in the cost.
 * 2. The alternation switch.
 * 3. The access, pinky, outer-column and home-row prices per character.
 * 4. A corpus without bigrams, without trigrams or without a character.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('scoring: typing_cost');

// The metrics that are sums over keystrokes (the loads of the fingers and hands
// and the bonuses take no part).
const KEYSTROKE = [
	'sfb',
	'row_jump',
	'sfb_distance',
	'lsb',
	'scissors',
	'half_scissors',
	'pinky_ring',
	'roll_in',
	'roll_out',
	'sfs',
	'redirect',
	'redirect_bad',
	'roll3_in',
	'roll3_out',
	'alternation',
	'pinky_load',
	'outer_column',
	'home_row',
	'distance'
];

/** Weights and grades all different, so that no term can stand for another. */
function distinct(data) {
	KEYSTROKE.forEach((id, i) => {
		data.weights[id] = 2 + i * 0.37;
	});
	Object.assign(data.grades.sfb, { same_row: 3, one_row: 5, two_rows: 7 });
	Object.assign(data.grades.row_jump, {
		adjacent: 2,
		one_apart: 3,
		index_pinky: 5,
		one_row: 7,
		two_rows: 11
	});
	Object.assign(data.grades.distance, { pinky: 2, ring: 3, middle: 5, index: 7, thumb: 11 });
}

const { engine: E, data } = loadAnalysis({ change: distinct });
const QWERTY = data.layouts.find((layout) => layout.id === 'qwerty');

// ===========================
// ======= 1/ Helpers ========
// ===========================

// Unshifted QWERTY characters only, no space: every corpus character is one
// press, so the stream's bigrams and trigrams are the text's own.
const TEXT =
	"qazqzaqwsxedcrfvtgbyhnujmikolp;/asdfdsafjkllkjrtyuiopjuytfdsawdvbnmaqpaz[];p[\\]=-09asasdfghjkl;'etdgedcgetb";

/** Minus the score's points of the keystroke metrics. */
const lost = (result, skip = []) =>
	-KEYSTROKE.filter((id) => !skip.includes(id)).reduce(
		(sum, id) => sum + result.score.contributions[id],
		0
	);

const near = (actual, expected) =>
	assert.ok(Math.abs(actual - expected) < 1e-9 * (1 + Math.abs(expected)), `${actual} ${expected}`);

// ====================================
// ======= 2/ The whole path ==========
// ====================================

check('the cost is what the keystroke metrics take from the score', () => {
	const corpus = E.ngramsFromText(TEXT);
	const result = E.analyse(QWERTY, corpus);
	// Every event happens, so every term of the sum is read.
	for (const id of KEYSTROKE) assert.ok(result.metrics[id] > 0, `${id} happens`);
	for (const grade of ['same_row', 'one_row', 'two_rows'])
		assert.ok(result.parts.sfb[grade] > 0, `sfb ${grade}`);
	near(result.typing.cost, lost(result));
});

check('alternation that is not rewarded leaves the cost', () => {
	data.grades.alternation.rewarded = false;
	const result = E.analyse(QWERTY, E.ngramsFromText(TEXT));
	data.grades.alternation.rewarded = true;
	assert.ok(result.metrics.alternation > 0);
	assert.equal(result.score.contributions.alternation, 0);
	near(result.typing.cost, lost(result));
});

// ====================================
// ======= 3/ Per character ===========
// ====================================

/** Leaves every keystroke weight at 0 but the given ones. */
function only(weights) {
	for (const id of KEYSTROKE) data.weights[id] = 0;
	Object.assign(data.weights, { modifier_usage: 0, altgr_usage: 0, dead_key_usage: 0 }, weights);
}

check('the access, finger and column prices are per character', () => {
	only({
		modifier_usage: 2,
		altgr_usage: 3,
		dead_key_usage: 5,
		pinky_load: 7,
		outer_column: 11,
		home_row: 13
	});
	const rows = {
		KeyF: ['f', 'F', null, null],
		KeyE: ['e', null, 'é', null],
		KeyD: [{ dead: 'x' }, null, null, null],
		KeyR: ['r', null, null, null],
		BracketRight: [']', null, null, null]
	};
	const layout = { id: 't', rows, dead: { x: { r: 'ŕ' } } };
	const cost = (chars) => E.measure(layout, { chars, bigrams: {} }).typing.cost;
	// 4 characters: « F » needs Shift, held by the right pinky; « é » AltGr, on
	// the right thumb. So 1 modifier, 1 AltGr... and « f » on the home row.
	near(cost({ f: 3, F: 1 }), (100 * (2 * 1 + 7 * 1 - 13 * 4)) / 4);
	near(cost({ é: 1, r: 3 }), (100 * (2 * 1 + 3 * 1)) / 4);
	// « ŕ » is the dead key (home row) then r; « ] » is a right pinky on the
	// outer column.
	near(cost({ ŕ: 1, r: 1 }), (100 * (5 * 1 - 13 * 1)) / 2);
	near(cost({ ']': 2, r: 2 }), (100 * (7 * 2 + 11 * 2)) / 4);
});

// ====================================
// ======= 4/ Small corpora ===========
// ====================================

check('a corpus without bigrams or trigrams costs its characters alone', () => {
	only({ home_row: 1 });
	const rows = { KeyF: ['f', null, null, null] };
	const cost = (ngrams) => E.measure({ id: 't', rows }, ngrams).typing.cost;
	assert.equal(cost({ chars: { f: 2 }, bigrams: {} }), -100);
	assert.equal(cost({ chars: {}, bigrams: {} }), 0);
});
