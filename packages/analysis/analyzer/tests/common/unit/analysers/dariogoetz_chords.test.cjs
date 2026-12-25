// packages/analysis/analyzer/tests/common/unit/analysers/dariogoetz_chords.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Optimizer Trigrams With Held Modifiers
 * DESCRIPTION:
 * A held modifier is a press of its own, so a character trigram stands for
 * many key trigrams. A model made for these checks puts every key under one
 * hand at a position on a line and prices a pair by its distance, so that each
 * key trigram's share of a sum can be read and added by hand.
 *
 * WHAT IS CHECKED:
 * 1. Secondary bigrams of trigrams with one or two modifiers on any character.
 * 2. A modifier held through several characters is not pressed again.
 * 3. The key trigrams several character trigrams share are summed before
 *    irregularity costs them.
 * ==============================================================================
 */

'use strict';

const { createChecks } = require('../lib/layout_analysis_modules.cjs');
const { near, scoresWith } = require('../lib/analysis_scores_board.cjs');

const check = createChecks('analysers: dariogoetz_chords');

const SECONDARY_WEIGHT = 0.1;
const IRREGULARITY_WEIGHT = 8.25;
// Every key is under the left hand: no hand switch in any trigram.
const KEPT = 0.7;

// ===========================
// ======= 1/ The model ======
// ===========================

// Shift, AltGr and three keys on a line; a pair costs the distance between its
// two places. The three letters below are a (0), p (100) and q (1000).
const PLACES = { KeyA: 0, ShiftRight: 1, AltRight: 10, KeyE: 100, KeyR: 1000 };
const scores = scoresWith('dariogoetz', (model) => {
	model.keys.ShiftRight.finger = 'lr';
	model.keys.AltRight.finger = 'lm';
	for (const [code, x] of Object.entries(PLACES)) model.keys[code].unbalancing = [x, 0];
	model.weights.finger_repeats = 0;
	model.weights.movement_pattern = 0;
	model.weights.no_handswitch_after_unbalancing_key = 1;
});
// X is a with both modifiers; P and Q hold Shift.
const LAYOUT = {
	id: 'chords',
	rows: {
		KeyA: ['a', null, null, 'X'],
		KeyE: ['p', 'P', null, null],
		KeyR: ['q', 'Q', null, null]
	}
};

const partsOf = (trigrams) =>
	scores.score('dariogoetz', LAYOUT, { chars: {}, bigrams: {}, trigrams }).parts;

/** Checks the summed first-to-last distances of the key trigrams of one trigram. */
const secondary = (trigram, expected) =>
	near(partsOf({ [trigram]: 1 }).secondary_bigrams, SECONDARY_WEIGHT * KEPT * expected, trigram);

// Two modifiers of one character are pressed in either order, 1/32 each.
const EITHER = 1 / 32;
// The three keys of X alone, in either order: Shift to a (1), AltGr to a (10).
const INSIDE_X = (1 + 10) * EITHER;

// ========================================
// ======= 2/ Two modifiers at once =======
// ========================================

check('two modifiers on the first character', () => {
	// a, Shift, AltGr each before p, q: to q 1000, 999, 990.
	const each = 1000 + 999 + 990;
	// Modifier, a, p: 99 and 90; both modifiers, p: 99 and 90 at 1/32.
	const within = (99 + 90) * (1 + EITHER);
	secondary('Xpq', each + within + INSIDE_X);
});

check('two modifiers on the middle character', () => {
	// p, then a or a modifier, then q: 900 each.
	const each = 3 * 900;
	// p, modifier, a: 100 twice; p, both modifiers: 90 and 99 at 1/32.
	const before = 2 * 100 + (90 + 99) * EITHER;
	// Modifier, a, q: 999 and 990; both modifiers, q: the same at 1/32.
	const after = (999 + 990) * (1 + EITHER);
	secondary('pXq', each + before + after + INSIDE_X);
});

check('two modifiers on the last character', () => {
	// p, q, then a, Shift or AltGr: 100, 99, 90.
	const each = 100 + 99 + 90;
	// q, modifier, a: 1000 twice; q, both modifiers: 990 and 999 at 1/32.
	const within = 2 * 1000 + (990 + 999) * EITHER;
	secondary('pqX', each + within + INSIDE_X);
});

// ====================================
// ======= 3/ A modifier held on ======
// ====================================

check('Shift held through the first two characters', () => {
	// p, q, a: 100. Shift, q, a: 1, once with Shift of P and once with that of
	// Q. p, Shift, a: 100. p, Shift, q: 900. Shift, p, q: 999. Shift after
	// Shift, or back on Shift, is not a press.
	secondary('PQa', 100 + 2 * 1 + 100 + 900 + 999);
});

check('Shift held through the last two characters', () => {
	// a, p, q: 1000. a, p, Shift: 1. a, Shift, q: 1000. a, Shift, p: 100.
	// Shift, p, q: 999. p, Shift, q: 900.
	secondary('aPQ', 1000 + 1 + 1000 + 100 + 999 + 900);
});

check('Shift on the first and last characters', () => {
	// p, a, q: 900. Shift, a, q: 999. p, a, Shift: 99. Shift, a, Shift: held.
	// Shift, p, a: 1. a, Shift, q: 1000.
	secondary('PaQ', 900 + 999 + 99 + 1 + 1000);
});

check('the same key around a held Shift', () => {
	// P then p, p: Shift, p, p once as Shift with the next two letters and once
	// as P's own pair with the next letter, 99 each. p, p then P: p, p, Shift
	// (99) and p, Shift, p (0).
	secondary('Ppp', 99 + 99);
	secondary('ppP', 99);
});

// ==========================================
// ======= 4/ Shared key trigrams ===========
// ==========================================

/** One key trigram's irregularity from its weight and its two distances. */
const irregular = (w, first, second) => (1 + w * first) * (1 + w * second) - 1;

check('the key trigrams two character trigrams share are summed before they cost', () => {
	// « pqa » is the keys p, q, a; « Pqa » adds one more of them, Shift q a and
	// Shift p q.
	const shared = irregular(2, 900, 1000);
	const held = irregular(1, 999, 1000) + irregular(1, 99, 900);
	near(
		partsOf({ pqa: 1, Pqa: 1 }).irregularity,
		(IRREGULARITY_WEIGHT * Math.sqrt(shared + held)) / 2,
		'pqa and Pqa'
	);
});

check('Shift after Shift adds no irregularity', () => {
	// « PQa »: p q a, p Shift a, p Shift q and Shift p q once, Shift q a twice.
	// Shift p Shift is a return to Shift: its two steps are priced (99 each).
	const sum =
		irregular(1, 900, 1000) +
		irregular(1, 99, 1) +
		irregular(1, 99, 999) +
		irregular(1, 99, 900) +
		irregular(2, 999, 1000) +
		irregular(1, 99, 99);
	near(partsOf({ PQa: 1 }).irregularity, IRREGULARITY_WEIGHT * Math.sqrt(sum), 'PQa');
});

check('counts weigh every key trigram', () => {
	near(
		partsOf({ Xpq: 5, 'pß?': 2 }).secondary_bigrams,
		partsOf({ Xpq: 1 }).secondary_bigrams,
		'a mean over the found trigrams'
	);
	const parts = partsOf({ Pqa: 3, aaa: 1 });
	// Shift p q 999, p q a 100, Shift q a 1; « aaa » costs nothing.
	near(parts.secondary_bigrams, (SECONDARY_WEIGHT * KEPT * 3 * (999 + 100 + 1)) / 4, 'Pqa');
});
