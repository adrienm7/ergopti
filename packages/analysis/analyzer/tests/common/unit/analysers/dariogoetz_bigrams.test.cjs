// packages/analysis/analyzer/tests/common/unit/analysers/dariogoetz_bigrams.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Optimizer Bigrams
 * DESCRIPTION:
 * The three bigram metrics of Keyboard Layout Optimizer (finger repeats,
 * movement pattern, no hand switch after an unbalancing key) on corpora of one
 * or two bigrams, each expected value worked by hand from the positions,
 * finger factors and lengths of the tool's model.
 *
 * WHAT IS CHECKED:
 * 1. Finger repeats: same key, stretch, curl, sideways, thumbs.
 * 2. Movement pattern: finger switch, rows, finger lengths, unbalancing.
 * 3. Unbalancing: the gap between two keys of one hand.
 * 4. Held modifiers as presses of their own.
 * 5. The mean over the bigrams found, line breaks included.
 * ==============================================================================
 */

'use strict';

const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { letterRows, near, scoresWith } = require('../lib/analysis_scores_board.cjs');

const check = createChecks('analysers: dariogoetz_bigrams');
const { engine, scores } = loadAnalysis();

// The tool's default weights.
const WEIGHT = { repeats: 780, movement: 100, unbalancing: 36 };
const PART = {
	repeats: 'finger_repeats',
	movement: 'movement_pattern',
	unbalancing: 'no_handswitch_after_unbalancing_key'
};

// ================================
// ======= 1/ A QWERTY board ======
// ================================

const ROWS = {
	...letterRows(),
	Semicolon: [';', null, null, null],
	Space: [' ', null, null, null]
};

/** The parts of a corpus of bigrams alone. */
function partsOf(bigrams, module = scores, rows = ROWS) {
	const ngrams = { chars: {}, bigrams, trigrams: {} };
	return module.score('dariogoetz', { id: 'bigrams', rows }, ngrams).parts;
}

/** Checks one metric, before its weight, of one bigram at a time. */
function costs(metric, expected, module) {
	for (const [bigram, cost] of Object.entries(expected))
		near(partsOf({ [bigram]: 1 }, module)[PART[metric]], WEIGHT[metric] * cost, bigram);
}

/** A fresh model with some of its constants changed. */
const changed = (change) => scoresWith('dariogoetz', change);

// ================================
// ======= 2/ Finger repeats ======
// ================================

check('one key twice costs the finger factor times the same-key offset', () => {
	// Factors: index 0.8, middle 1, ring 1.1, pinky 1.2, thumb 1.2; offset 0.25.
	costs('repeats', {
		ff: 0.8 * 0.25,
		dd: 0.25,
		ss: 1.1 * 0.25,
		aa: 1.2 * 0.25,
		jj: 0.8 * 0.25,
		'  ': 1.2 * 0.25
	});
});

check('a stretch up costs 1.2 a row, a curl down 1.1, a sideways step 1.5', () => {
	costs('repeats', {
		fr: 0.8 * (0.25 + 1.2),
		rf: 0.8 * (0.25 + 1.1),
		vr: 0.8 * (0.25 + 2 * 1.2),
		rv: 0.8 * (0.25 + 2 * 1.1),
		fg: 0.8 * (0.25 + 1.5),
		gf: 0.8 * (0.25 + 1.5),
		rb: 0.8 * (0.25 + 2 * 1.1 + 1.5),
		br: 0.8 * (0.25 + 2 * 1.2 + 1.5),
		tv: 0.8 * (0.25 + 2 * 1.1 + 1.5),
		vt: 0.8 * (0.25 + 2 * 1.2 + 1.5),
		yn: 0.8 * (0.25 + 2 * 1.1),
		yj: 0.8 * (0.25 + 1.1 + 1.5),
		hu: 0.8 * (0.25 + 1.2 + 1.5)
	});
});

check('two fingers or two hands repeat no finger', () => {
	costs('repeats', { fd: 0, fj: 0, jf: 0, ' f': 0, 'f ': 0, qp: 0 });
});

check('a thumb moves sideways first: inward as a stretch, outward as a curl', () => {
	// Three letter keys lent to the thumbs. The space bar is column 6, row 4;
	// V column 5, row 3; N and M columns 13 and 14, row 3.
	const module = changed((model) => {
		model.keys.KeyV.finger = 'lt';
		model.keys.KeyN.finger = 'rt';
		model.keys.KeyM.finger = 'rt';
		model.keys.KeyU.finger = 'rt';
	});
	costs(
		'repeats',
		{
			'v ': 1.2 * (0.25 + 1.2 + 1.5),
			' v': 1.2 * (0.25 + 1.1 + 1.5),
			mn: 1.2 * (0.25 + 1.2),
			nm: 1.2 * (0.25 + 1.1),
			// U is above M, two rows up: sideways for a thumb.
			mu: 1.2 * (0.25 + 2 * 1.5),
			// U (column 14, row 1) to N (column 13, row 3).
			un: 1.2 * (0.25 + 1.2 + 2 * 1.5),
			' n': 0
		},
		module
	);
});

// ===================================
// ======= 3/ Movement pattern =======
// ===================================

check('one row: a tenth of the cost of the finger switch', () => {
	costs('movement', {
		as: 4 * 0.1,
		ad: 2 * 0.1,
		sa: 6 * 0.1,
		sd: 2 * 0.1,
		sf: 0.1 * 0.1,
		da: 3 * 0.1,
		ds: 5 * 0.1,
		df: 0.6 * 0.1,
		fa: 0.1 * 0.1,
		fs: 0.3 * 0.1,
		fd: 0.9 * 0.1,
		af: 0,
		jk: 0.9 * 0.1,
		';l': 4 * 0.1
	});
});

check('other rows: the square of the gap, tripled against the finger lengths', () => {
	// Lengths: middle 3, ring and index 2, pinky 1. Down onto a longer finger or
	// up onto a shorter one costs 1 + 2 per unit of length.
	costs('movement', {
		// Ring to middle: down against, up with.
		wd: 2 * 1.1 * 3,
		se: 2 * 1.1,
		// Middle to ring: up against, down with.
		dw: 5 * 1.1 * 3,
		es: 5 * 1.1,
		// Pinky to middle, two units: down against, up with.
		pk: 2 * 1.1 * 5 * 1.15,
		ae: 2 * 1.1,
		// Equal lengths, two rows.
		wv: 0.1 * 4.1,
		vw: 0.3 * 4.1
	});
});

check('the unbalancing gap of the two keys raises the movement by half of it', () => {
	costs('movement', {
		// G (1, 0) to D (0, 0).
		gd: 0.9 * 0.1 * 1.5,
		// T (1, 1) to C (0.5, −0.5), down two rows onto the longer middle finger.
		tc: 0.9 * 4.1 * 3 * (1 + 0.5 * (0.5 + 1.5)),
		// B (2, −0.5) to X (0.5, −0.5).
		bx: 0.3 * 0.1 * (1 + 0.5 * 1.5),
		// X (0.5, −0.5) to T (1, 1), up two rows between equal fingers.
		xt: 0.1 * 4.1 * (1 + 0.5 * (0.5 + 1.5))
	});
});

check('no movement between two hands, on one finger or with a thumb', () => {
	// The switches a model could price there are never read.
	const module = changed((model) => {
		Object.assign(model.movement_pattern.finger_switch, {
			'thumb>index': 7,
			'index>thumb': 7,
			'thumb>thumb': 7,
			'index>index': 7
		});
	});
	costs('movement', { fk: 0, kf: 0, fr: 0, ff: 0, fj: 0, ' f': 0, 'f ': 0, '  ': 0 }, module);
});

// ==============================
// ======= 4/ Unbalancing =======
// ==============================

check('two keys of one hand: the gap between their unbalancing positions', () => {
	costs('unbalancing', {
		tf: 1 + 1,
		ft: 1 + 1,
		tc: 0.5 + 1.5,
		bx: 1.5,
		bt: 1 + 1.5,
		yu: 1 + 0.5,
		ff: 0,
		tj: 0,
		jt: 0,
		't ': 0,
		' t': 0
	});
});

// ===============================
// ======= 5/ The modifiers ======
// ===============================

/**
 * A chord on one hand: X is typed on A with Shift and AltGr, all under left
 * fingers. Only the first unbalancing coordinate differs, so the cost of two
 * presses is the gap between these numbers.
 */
const CHORD_AT = { KeyA: 0, ShiftRight: 1, AltRight: 10, KeyE: 100 };
const chord = changed((model) => {
	model.keys.ShiftRight.finger = 'lr';
	model.keys.AltRight.finger = 'lm';
	for (const [code, x] of Object.entries(CHORD_AT)) model.keys[code].unbalancing = [x, 0];
});
const CHORD_ROWS = { KeyA: ['a', null, null, 'X'], KeyE: ['e', 'E', null, null] };

/** Checks the unbalancing of a corpus of one bigram of the chord layout. */
const chordCosts = (bigram, expected) =>
	near(
		partsOf({ [bigram]: 1 }, chord, CHORD_ROWS)[PART.unbalancing],
		WEIGHT.unbalancing * expected,
		bigram
	);

// Within X: Shift to A 1, AltGr to A 10, and the two modifiers (9 apart) in
// both orders at 1/32 each.
const WITHIN_X = 1 + 10 + (2 * 9) / 32;

check('a held modifier pairs with the keys of both characters and within its own', () => {
	// X then e: A, Shift and AltGr each to E.
	chordCosts('Xe', 100 + 99 + 90 + WITHIN_X);
	chordCosts('eX', 100 + 99 + 90 + WITHIN_X);
	// A to E 100, Shift within E twice (99), A to Shift 1.
	chordCosts('aE', 100 + 1 + 99);
	chordCosts('Ea', 100 + 1 + 99);
});

check('a held modifier repeats the finger of the next key when both share it', () => {
	// The left Shift of J (column 0, row 3), then A (column 2, row 2): one row
	// up and two columns sideways under the left pinky.
	costs('repeats', { Ja: 1.2 * (0.25 + 1.2 + 2 * 1.5) });
});

check('a modifier held through two characters is not repeated', () => {
	// Shift to AltGr and back (9 each), Shift and AltGr to A, A to each.
	chordCosts('XX', 2 * 9 + 2 * (1 + 10) + 2 * WITHIN_X);
	// E to E 0; Shift to E and E to Shift 99 each; within both 99 each.
	chordCosts('EE', 4 * 99);
	// On the real board F and D share the right Shift: no repeat, but the two
	// left keys move as « fd » does.
	near(partsOf({ FD: 1 }).finger_repeats, 0, 'FD repeats');
	near(partsOf({ FD: 1 }).movement_pattern, WEIGHT.movement * 0.9 * 0.1, 'FD movement');
});

// ===============================
// ======= 6/ The mean ===========
// ===============================

check('the metrics are means over the bigrams found, each by its count', () => {
	const parts = partsOf({ ff: 3, fr: 1, dw: 2, fß: 5, ßf: 7, tf: 2 });
	near(
		parts.finger_repeats,
		(WEIGHT.repeats * (3 * 0.2 + 0.8 * 1.45 + 2 * 0.8 * (0.25 + 1.1 + 1.5))) / 8,
		'repeats'
	);
	near(parts.movement_pattern, (WEIGHT.movement * 2 * 5 * 1.1 * 3) / 8, 'movement');
	// R is at (0, 0.1), T at (1, 1).
	near(parts.no_handswitch_after_unbalancing_key, (WEIGHT.unbalancing * (0.1 + 4)) / 8, 'gap');
});

check('Enter is typed, and a bigram from a line break to a character is found at no cost', () => {
	const text = (value) =>
		scores.score('dariogoetz', { id: 'breaks', rows: ROWS }, engine.ngramsFromText(value)).parts;
	// Semicolon (column 17) to Enter (column 20), one row, the pinky.
	const toEnter = 1.2 * (0.25 + 1.5 * 3);
	near(text(';\n').finger_repeats, WEIGHT.repeats * toEnter, 'to Enter');
	near(text(';\n;').finger_repeats, (WEIGHT.repeats * toEnter) / 2, 'and back');
	near(text(';\nß').finger_repeats, (WEIGHT.repeats * toEnter) / 2, 'to an unknown character');
	near(text('\n\n').finger_repeats, WEIGHT.repeats * 1.2 * 0.25, 'two line breaks');
});
