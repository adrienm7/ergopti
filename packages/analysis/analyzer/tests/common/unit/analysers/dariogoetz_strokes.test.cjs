// packages/analysis/analyzer/tests/common/unit/analysers/dariogoetz_strokes.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Optimizer Key Presses
 * DESCRIPTION:
 * Which key and held modifiers Keyboard Layout Optimizer presses for a
 * character, and what its character metrics (key costs, modifier usage, finger
 * balance, hand disbalance) give for a corpus of a few characters, worked by
 * hand from the model's key costs and intended finger loads.
 *
 * WHAT IS CHECKED:
 * 1. The cheapest key of a character, its modifiers' costs added: Shift of the
 *    other hand, AltGr; a tie within the model's margin goes to the lower layer.
 * 2. Enter, keys the board lacks, characters no key types.
 * 3. Finger balance and hand disbalance, thumbs left out.
 * 4. The user's fingering.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { near, scoresWith } = require('../lib/analysis_scores_board.cjs');

const check = createChecks('analysers: dariogoetz_strokes');
const { scores } = loadAnalysis();

// The tool's default weights of the metrics below.
const WEIGHT = { balance: 50, disbalance: 40, modifiers: 100, costs: 20 };
const base = (cell) => [cell, null, null, null];

// ==========================
// ======= 1/ Helpers =======
// ==========================

/** The parts of a corpus of characters alone. */
function partsOf(rows, chars, { options, module = scores } = {}) {
	const ngrams = { chars, bigrams: {}, trigrams: {} };
	return module.score('dariogoetz', { id: 'strokes', rows }, ngrams, options).parts;
}

/** Checks the unweighted cost of the presses that type one character. */
function costs(rows, char, expected, settings) {
	const parts = partsOf(rows, { [char]: 1 }, settings);
	near(parts.key_costs, WEIGHT.costs * expected, `key cost of ${char}`);
}

/**
 * A model whose tie margin is half a point (an exact double) and whose F, J
 * and D keys cost what a check needs.
 */
function withCosts(keyCosts) {
	return scoresWith('dariogoetz', (model) => {
		model.cost_tie = 0.5;
		for (const [code, cost] of Object.entries(keyCosts)) model.keys[code].cost = cost;
	});
}

// ===============================
// ======= 2/ Key choice =========
// ===============================

check('a key costs itself, plus each modifier it is typed with', () => {
	const rows = { KeyF: ['f', 'F', '€', '¢'], KeyJ: ['j', 'J', '@', '#'] };
	// F costs 3, held with the right Shift (19); J costs 3, with the left (20);
	// AltGr costs 10.
	costs(rows, 'f', 3);
	costs(rows, 'F', 3 + 19);
	costs(rows, '€', 3 + 10);
	costs(rows, '¢', 3 + 19 + 10);
	costs(rows, 'j', 3);
	costs(rows, 'J', 3 + 20);
	costs(rows, '@', 3 + 10);
	costs(rows, '#', 3 + 20 + 10);
});

check('the cheapest key of a character types it, whichever comes first on the board', () => {
	// B costs 30, F 3, Q 16.
	costs({ KeyB: base('x'), KeyF: base('x') }, 'x', 3);
	costs({ KeyQ: base('x'), KeyB: base('x') }, 'x', 16);
	// A Shift press on F (22) loses to Q at the base (16), wins over B (30).
	costs({ KeyQ: base('x'), KeyF: ['f', 'x', null, null] }, 'x', 16);
	costs({ KeyB: base('x'), KeyF: ['f', 'x', null, null] }, 'x', 22);
	// AltGr on E (15) wins over Q (16); both modifiers on E (34) lose to B (30).
	costs({ KeyQ: base('x'), KeyE: ['e', null, 'x', null] }, 'x', 15);
	costs({ KeyB: base('x'), KeyE: ['e', null, null, 'x'] }, 'x', 30);
});

check('two costs closer than the margin: the lower layer wins', () => {
	// The board's order puts D's row before F's. AltGr on D: 3 + 10 = 13.
	const rows = { KeyD: ['d', null, 'x', null], KeyF: base('x') };
	// Base F dearer by a quarter point: a tie, the base layer is kept.
	costs(rows, 'x', 13.25, { module: withCosts({ KeyF: 13.25 }) });
	// Dearer by the margin or more: no tie.
	costs(rows, 'x', 13, { module: withCosts({ KeyF: 13.5 }) });
	costs(rows, 'x', 13, { module: withCosts({ KeyF: 14 }) });
	// Cheaper by exactly the margin: neither a better cost nor a tie.
	costs(rows, 'x', 13, { module: withCosts({ KeyF: 12.5 }) });
	costs(rows, 'x', 12.25, { module: withCosts({ KeyF: 12.25 }) });
});

check('two costs closer than the margin on one layer, or a higher layer: the first stays', () => {
	const same = { KeyD: base('x'), KeyF: base('x') };
	costs(same, 'x', 3, { module: withCosts({ KeyD: 3, KeyF: 2.75 }) });
	costs(same, 'x', 3, { module: withCosts({ KeyD: 3, KeyF: 3.25 }) });
	costs(same, 'x', 2.25, { module: withCosts({ KeyD: 3, KeyF: 2.25 }) });
	const higher = { KeyD: base('x'), KeyF: ['f', null, 'x', null] };
	costs(higher, 'x', 13, { module: withCosts({ KeyD: 13, KeyF: 2.75 }) });
});

check('a modifier key does not type its own layer', () => {
	const rows = { AltRight: ['r', null, 'x', null] };
	near(partsOf(rows, { x: 1 }).not_found_pct, 100, 'AltGr on AltGr');
	costs(rows, 'r', 10);
});

check('dead keys, texts of several characters and keys off the board type nothing', () => {
	const rows = {
		KeyF: ['f', 'xy', { dead: 'acute' }, null],
		KanaMode: base('k')
	};
	near(partsOf(rows, { f: 1, x: 1, y: 1, k: 1 }).not_found_pct, 75, 'not found');
	near(partsOf(rows, { f: 1, x: 1 }).key_costs, WEIGHT.costs * 3, 'the found ones only');
});

check('a line break is typed on Enter, or on the key the layout breaks lines with', () => {
	costs({ KeyF: base('f') }, '\n', 6);
	costs({ KeyB: base('\n') }, '\n', 30);
});

// ================================
// ======= 3/ Modifier usage ======
// ================================

check('modifier usage: the held modifiers per found character', () => {
	const rows = { KeyF: ['f', 'F', '€', '¢'] };
	// 0, 1, 1 and 2 modifiers, by 5, 1, 2 and 1 occurrences: 5 of 9.
	const parts = partsOf(rows, { f: 5, F: 1, '€': 2, '¢': 1, ß: 3 });
	near(parts.modifier_usage, (WEIGHT.modifiers * 5) / 9, 'modifier usage');
	// 9 F presses, 2 Shift presses, 3 AltGr presses.
	near(parts.key_costs, (WEIGHT.costs * (9 * 3 + 2 * 19 + 3 * 10)) / 9, 'key costs');
	near(parts.not_found_pct, 25, 'not found');
});

// =============================
// ======= 4/ The hands ========
// =============================

const HOME = {
	KeyA: base('a'),
	KeyF: base('f'),
	KeyJ: base('j'),
	Semicolon: base(';'),
	Space: base(' ')
};

check('finger balance: the spread of the loads over the intended ones', () => {
	// The eight fingers are meant to press 1, 1.6, 2, 2, 2, 2, 1.6 and 1: 13.2.
	// All on the left index: its ratio is 13.2 / 2 = 6.6, the others 0. The
	// sample deviation of one value v among eight, seven of them 0, is v / √8.
	near(partsOf(HOME, { f: 3 }).finger_balance, (WEIGHT.balance * 6.6) / Math.sqrt(8), 'one finger');
	near(partsOf(HOME, { a: 3 }).finger_balance, (WEIGHT.balance * 13.2) / Math.sqrt(8), 'a pinky');
	// Three quarters and one quarter: ratios 4.95 and 1.65, mean 0.825, squares
	// of the gaps 4.125² + 0.825² + 6 × 0.825² = 21.78, over 7. Thumbs apart.
	near(
		partsOf(HOME, { f: 3, j: 1, ' ': 9 }).finger_balance,
		WEIGHT.balance * Math.sqrt(21.78 / 7),
		'two fingers'
	);
});

check('hand disbalance: half the gap between the two hands, thumbs apart', () => {
	near(partsOf(HOME, { f: 3, j: 1, ' ': 9 }).hand_disbalance, WEIGHT.disbalance / 4, 'left');
	near(partsOf(HOME, { a: 1, ';': 2, j: 1 }).hand_disbalance, WEIGHT.disbalance / 4, 'right');
	near(partsOf(HOME, { f: 1, j: 1 }).hand_disbalance, 0, 'even');
	near(partsOf(HOME, { ';': 1 }).hand_disbalance, WEIGHT.disbalance / 2, 'one hand');
});

check('a corpus the thumbs type alone has no balance to measure', () => {
	const parts = partsOf(HOME, { ' ': 2 });
	assert.equal(parts.finger_balance, 0);
	assert.equal(parts.hand_disbalance, 0);
	near(parts.key_costs, WEIGHT.costs * 3, 'the space bar');
});

check('the score is the sum of the metrics; empty tables score zero', () => {
	const layout = { id: 'sum', rows: HOME };
	// One F: balance as above, one hand, key cost 3.
	const one = scores.score('dariogoetz', layout, { chars: { f: 1, ß: 1 }, bigrams: {} });
	near(one.value, (50 * 6.6) / Math.sqrt(8) + 20 + 20 * 3, 'one character');
	const none = scores.score('dariogoetz', layout, { chars: {}, bigrams: {}, trigrams: {} });
	assert.equal(none.value, 0);
	assert.equal(Object.keys(none.parts).length, 13);
	for (const [name, value] of Object.entries(none.parts)) assert.ok(value === 0, name);
});

// ====================================
// ======= 5/ The user's fingers ======
// ====================================

check('the custom fingering moves the load and the Shift key', () => {
	const rows = { KeyF: ['f', 'F', null, null] };
	// The left index then rests on R: a home key belongs to its finger.
	const under = (finger) => ({
		options: {
			fingering: 'custom',
			profile: { fingers: { KeyF: finger }, home: { li: 'KeyR' } }
		}
	});
	// F under the right index takes the left Shift (20), not the right one (19).
	costs(rows, 'F', 3 + 20, under('ri'));
	// The ring finger is meant to press 1.6 of 13.2.
	const parts = partsOf(rows, { f: 1 }, under('lr'));
	near(parts.finger_balance, (WEIGHT.balance * 8.25) / Math.sqrt(8), 'ring finger');
});
