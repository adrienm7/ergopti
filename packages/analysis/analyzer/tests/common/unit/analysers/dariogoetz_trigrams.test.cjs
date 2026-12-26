// packages/analysis/analyzer/tests/common/unit/analysers/dariogoetz_trigrams.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Layout Optimizer Trigrams
 * DESCRIPTION:
 * The trigram metrics of Keyboard Layout Optimizer on QWERTY, one trigram at a
 * time: which keys count as a hand kept, a pause or a roll is read off the
 * board by hand, and the costs from the tool's model.
 *
 * WHAT IS CHECKED:
 * 1. No hand switch in a trigram: its classes and the index factor.
 * 2. Inward and outward rolls, per hundred trigrams of the corpus.
 * 3. Irregularity and secondary bigrams of plain keys, the pause after a
 *    comma or a period included.
 * 4. Line breaks, untypable characters and counts.
 * ==============================================================================
 */

'use strict';

const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { letterRows, near, scoresWith } = require('../lib/analysis_scores_board.cjs');

const check = createChecks('analysers: dariogoetz_trigrams');
const { scores } = loadAnalysis();

// The tool's default weights.
const WEIGHT = {
	no_handswitch_in_trigram: 400,
	irregularity: 8.25,
	secondary_bigrams: 0.1,
	oxey_inward_rolls: -2,
	oxey_outward_rolls: -1
};
// Secondary bigrams: the first and last key, by whether the hand is kept.
const KEPT = 0.7;
const SWITCHED = 0.8;

// ================================
// ======= 1/ A QWERTY board ======
// ================================

const ROWS = {
	...letterRows(),
	Semicolon: [';', ':', null, null],
	Comma: [',', '<', null, null],
	Period: ['.', '>', null, null],
	Space: [' ', null, null, null]
};

/** The parts of a corpus of trigrams alone. */
function partsOf(trigrams, { module = scores, rows = ROWS } = {}) {
	const ngrams = { chars: {}, bigrams: {}, trigrams };
	return module.score('dariogoetz', { id: 'trigrams', rows }, ngrams).parts;
}

/** Checks one metric, before its weight, of one trigram at a time. */
function costs(metric, expected, settings) {
	for (const [trigram, cost] of Object.entries(expected))
		near(
			partsOf({ [trigram]: 1 }, settings)[metric],
			WEIGHT[metric] * cost,
			`${metric} of ${JSON.stringify(trigram)}`
		);
}

/** Checks the inward and outward rolls (0 or 1) of one trigram at a time. */
function rolls(expected, settings) {
	for (const [trigram, [inward, outward]] of Object.entries(expected)) {
		// One trigram of one is a hundred per cent.
		costs('oxey_inward_rolls', { [trigram]: 100 * inward }, settings);
		costs('oxey_outward_rolls', { [trigram]: 100 * outward }, settings);
	}
}

/** Settings with a model some of whose constants are changed. */
const changed = (change) => ({ module: scoresWith('dariogoetz', change) });

// ================================
// ======= 2/ The hand kept =======
// ================================

check('three keys of one hand in one direction cost 1, half with an index', () => {
	costs('no_handswitch_in_trigram', {
		asd: 1,
		dsa: 1,
		';lk': 1,
		sdf: 0.5,
		fds: 0.5,
		jkl: 0.5
	});
});

check('a change of direction costs 2, half with an index wherever it is', () => {
	costs('no_handswitch_in_trigram', {
		sda: 2,
		sad: 2,
		dsf: 1,
		fsd: 1,
		sfd: 1,
		dfa: 1,
		'l;k': 2
	});
});

check('a finger pressed twice running costs 2, coming back to a key half', () => {
	costs('no_handswitch_in_trigram', {
		wsa: 2,
		aws: 2,
		dds: 2,
		sdd: 2,
		frd: 1,
		dfr: 1,
		sds: 0.5,
		dfd: 0.25,
		fdf: 0.25
	});
});

check('one key three times has a price of its own', () => {
	const settings = changed((model) => {
		model.no_handswitch_in_trigram.factor_same_key = 3;
	});
	costs('no_handswitch_in_trigram', { sss: 3, fff: 1.5, sdd: 2, dds: 2, sds: 0.5 }, settings);
	costs('no_handswitch_in_trigram', { sss: 0 });
});

check('a hand switch, a thumb or a held modifier leaves the trigram out', () => {
	costs('no_handswitch_in_trigram', {
		jas: 0,
		asj: 0,
		ajs: 0,
		' as': 0,
		'a s': 0,
		'as ': 0,
		// The left Shift of J beside two left keys.
		Jas: 0,
		aJs: 0,
		asJ: 0
	});
	// The keys of upper-case letters count as those of their lower case.
	costs('no_handswitch_in_trigram', { ASD: 1, ASd: 1, aSD: 1, asD: 1 });
});

check('two fingers on one column change no direction', () => {
	// R lent to the middle finger (column 5, as F) and T to the ring (column 6).
	const settings = changed((model) => {
		model.keys.KeyR.finger = 'lm';
		model.keys.KeyT.finger = 'lr';
	});
	costs('no_handswitch_in_trigram', { sfr: 0.5, rfs: 0.5, rft: 0.5, tfr: 0.5 }, settings);
});

// =======================
// ======= 3/ Rolls ======
// =======================

check('a roll is two keys of one hand beside one of the other', () => {
	rolls({
		asj: [1, 0],
		saj: [0, 1],
		jas: [1, 0],
		jsa: [0, 1],
		lkf: [1, 0],
		klf: [0, 1],
		flk: [1, 0],
		fkl: [0, 1],
		asd: [0, 0],
		dsa: [0, 0],
		aja: [0, 0],
		jaj: [0, 0]
	});
});

check('one finger rolls outward only, one column neither way', () => {
	rolls({ rtj: [0, 0], trj: [0, 1], frj: [0, 0], jfr: [0, 0], ujf: [0, 0] });
	const settings = changed((model) => {
		model.keys.KeyR.finger = 'lm';
		model.keys.KeyU.finger = 'rm';
	});
	rolls({ frj: [0, 0], jrf: [0, 0], juf: [0, 0], fju: [0, 0] }, settings);
});

check('no roll with a thumb or a held modifier', () => {
	rolls({ ' aj': [0, 0], 'a j': [0, 0], 'j a': [0, 0], 'ja ': [0, 0] });
	// The left Shift of J is in column 0, left of every letter.
	rolls({ Jsk: [0, 0], aJj: [0, 0], kaJ: [0, 0] });
});

check('no roll with Enter, or a character whose key breaks lines at the base', () => {
	rolls({ 'a;\n': [0, 0] });
	const rows = { ...ROWS, Enter: ['\n', 'N', null, null] };
	rolls({ 'a;N': [0, 0], lNa: [0, 0], Nla: [0, 0] }, { rows });
	// The same three keys roll when Enter types something else, its Shift
	// character included, though a line break is still typed there.
	const other = { ...ROWS, Enter: ['+', 'N', null, null] };
	rolls({ 'l+a': [0, 1], '+la': [1, 0], lNa: [0, 1], Nla: [1, 0] }, { rows: other });
});

check('rolls are per hundred trigrams, those not found included', () => {
	const parts = partsOf({ asj: 1, saj: 2, asd: 1, aßj: 4 });
	near(parts.oxey_inward_rolls, (-2 * 100) / 8, 'inward');
	near(parts.oxey_outward_rolls, (-1 * 200) / 8, 'outward');
	near(parts.no_handswitch_in_trigram, 400 / 4, 'the others divide by the found ones');
});

// ================================================
// ======= 4/ Irregularity, secondary bigrams =====
// ================================================

// Weighted bigram costs on the home row (movement 100, the finger switch at a
// tenth) and of a key pressed twice (finger repeats 780, offset 0.25).
const COST = {
	fd: 100 * 0.9 * 0.1,
	ds: 100 * 5 * 0.1,
	fs: 100 * 0.3 * 0.1,
	sd: 100 * 2 * 0.1,
	ss: 780 * 1.1 * 0.25
};

check('irregularity: the root of (1 + w c₁)(1 + w c₂) − 1 over the trigrams', () => {
	costs('irregularity', {
		fds: Math.sqrt((1 + COST.fd) * (1 + COST.ds) - 1),
		sds: Math.sqrt((1 + COST.sd) * (1 + COST.ds) - 1),
		// A free second pair leaves the first one's cost.
		fdj: Math.sqrt(COST.fd),
		jaj: 0
	});
	const parts = partsOf({ fds: 2, sdj: 3 });
	const sum = (1 + 2 * COST.fd) * (1 + 2 * COST.ds) - 1 + 3 * COST.sd;
	near(parts.irregularity, (WEIGHT.irregularity * Math.sqrt(sum)) / 5, 'counts');
});

check('a trigram cheaper than nothing adds no irregularity', () => {
	// Movement paid back: S to D is −0.4, D to S −1: (0.6)(0) − 1 below zero.
	const settings = changed((model) => {
		model.weights.movement_pattern = -2;
	});
	costs('irregularity', { sds: 0 }, settings);
});

check('secondary bigrams: the first and last key, dearer when the hands alternate', () => {
	costs('secondary_bigrams', {
		fds: KEPT * COST.fs,
		sjs: SWITCHED * COST.ss,
		fjs: SWITCHED * COST.fs,
		sds: KEPT * COST.ss,
		fsj: 0
	});
	near(
		partsOf({ fds: 3, fjs: 1 }).secondary_bigrams,
		(0.1 * (3 * KEPT + SWITCHED) * COST.fs) / 4,
		'counts'
	);
});

// Comma (column 15, row 3) up to K (row 2) under the middle finger, the space
// bar under the other hand's thumb between them.
const COMMA_TO_K = SWITCHED * 780 * (0.25 + 1.2);
// Period up to L, the ring finger.
const PERIOD_TO_L = SWITCHED * 780 * 1.1 * (0.25 + 1.2);

check('a comma or a period, a space and a character are a pause', () => {
	costs('secondary_bigrams', { ', k': 0, '. l': 0 });
	// A held comma or period key is the same key.
	costs('secondary_bigrams', { '< k': 0, '> l': 0 });
	costs('secondary_bigrams', {
		// Another character between, another one before, or no pause after.
		',fk': COMMA_TO_K,
		'.fl': PERIOD_TO_L,
		'i k': SWITCHED * 780 * (0.25 + 1.1),
		', ,': SWITCHED * 780 * 0.25,
		'. .': SWITCHED * 780 * 1.1 * 0.25
	});
});

check('the Shift character of a comma key pauses though a cheaper key types the comma', () => {
	// F (cost 3) types the comma instead of its own key (cost 20), whose Shift
	// character is still named by that key's base symbol.
	const rows = { ...ROWS, KeyF: [',', null, null, null] };
	costs('secondary_bigrams', { '< k': 0 }, { rows });
});

check('a comma and two spaces are no pause', () => {
	// The space on K, where a comma before it is felt.
	const rows = { ...ROWS, KeyK: [' ', null, null, null] };
	delete rows.Space;
	costs('secondary_bigrams', { ',  ': KEPT * 780 * (0.25 + 1.2) }, { rows });
});

// =====================================
// ======= 5/ Breaks and counts ========
// =====================================

check('a trigram from a line break to a character is found at no cost', () => {
	// Enter is a right pinky key, column 20: outside the « k, l » direction.
	costs('no_handswitch_in_trigram', {
		'kl\n': 1,
		'k\n\n': 2,
		'k\nl': 0,
		'\nlk': 0,
		'\n\nl': 0,
		'\nk\n': 0
	});
	near(partsOf({ 'kl\n': 1, '\nlk': 1 }).no_handswitch_in_trigram, 400 / 2, 'found');
	near(partsOf({ 'kl\n': 1, 'k\nl': 2 }).no_handswitch_in_trigram, 400 / 3, 'found');
	// Found before any key is looked up.
	near(partsOf({ 'kl\n': 1, '\nßk': 1 }).no_handswitch_in_trigram, 400 / 2, 'untypable');
	costs('irregularity', { '\n\n\n': Math.sqrt((1 + 780 * 1.2 * 0.25) ** 2 - 1) });
});

check('a trigram with a character no key types is not found, wherever it stands', () => {
	const parts = partsOf({ asd: 1, ßsd: 5, aßd: 6, asß: 7 });
	near(parts.no_handswitch_in_trigram, 400, 'hand kept');
	near(parts.secondary_bigrams, 0.1 * KEPT * 100 * 2 * 0.1, 'secondary');
});
