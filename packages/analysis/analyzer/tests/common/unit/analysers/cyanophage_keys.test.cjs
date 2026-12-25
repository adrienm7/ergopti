// packages/analysis/analyzer/tests/common/unit/analysers/cyanophage_keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Cyanophage Optimiser Key Metrics
 * DESCRIPTION:
 * Hand-worked checks of the key-based metrics of the Cyanophage optimiser score
 * (analyser scores documentation, « Cyanophage optimiser »): which key
 * pair or triple counts as same-finger, scissors, wide scissors, lateral
 * stretch or skipgram on its 3 x 12 matrix, which key types a character, the
 * hands and vowels, and the score's sum of weighted terms.
 *
 * WHAT IS CHECKED:
 * 1. Each bigram class on one word, whose input length is its characters plus
 *    one space.
 * 2. Skipgrams, the effort of a character, duplicate and unusable cells.
 * 3. Hands, vowels and hand balance.
 * 4. The score against the documented weights and floors.
 * 5. The user's finger model (« custom » fingering).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { layoutOf, near } = require('../lib/analysis_scores_layouts.cjs');

const check = createChecks('analysers: cyanophage_keys');
const { engine: E, scores: S } = loadAnalysis();

// A word seen more often than the tool's trigram threshold (30) keeps them.
const OFTEN = 31;

// The physical keys of the characters used here (the QWERTY positions).
const KEYS = {
	KeyQ: 'q',
	KeyW: 'w',
	KeyE: 'e',
	KeyR: 'r',
	KeyT: 't',
	KeyY: 'y',
	KeyU: 'u',
	KeyI: 'i',
	KeyO: 'o',
	KeyP: 'p',
	KeyA: 'a',
	KeyS: 's',
	KeyD: 'd',
	KeyF: 'f',
	KeyG: 'g',
	KeyH: 'h',
	KeyJ: 'j',
	KeyK: 'k',
	KeyL: 'l',
	Semicolon: ';',
	KeyZ: 'z',
	KeyX: 'x',
	KeyC: 'c',
	KeyV: 'v',
	KeyB: 'b',
	KeyN: 'n',
	KeyM: 'm',
	Comma: ',',
	Period: '.',
	Slash: '/'
};

// ===========================
// ======= 1/ Helpers ========
// ===========================

const QWERTY = layoutOf(KEYS);

/**
 * The parts Cyanophage gives a text.
 * @param {string} text - Corpus.
 * @param {object} [layout] - Layout, QWERTY by default.
 * @param {object} [options] - score() options.
 * @returns {object} The parts.
 */
function parts(text, layout = QWERTY, options = undefined) {
	return S.score('cyanophage', layout, E.ngramsFromText(text), options).parts;
}

const PAIR_METRICS = ['sfb', 'psfb', 'rsfb', 'scissors', 'prscissors', 'wide_scissors', 'lsb'];

/**
 * Asserts which pair metrics one two-letter word counts. The word « ab » is
 * three characters long with its space, so one occurrence is a third.
 * @param {string} word - Two characters.
 * @param {object} expected - Metric to occurrences (weighted for lsb).
 * @param {object} [layout] - Layout.
 * @param {object} [options] - score() options.
 */
function pairCounts(word, expected, layout, options) {
	const got = parts(word, layout, options);
	for (const metric of PAIR_METRICS)
		near(got[metric], (100 * (expected[metric] || 0)) / 3, `${word} ${metric}`);
}

// ===============================
// ======= 2/ Bigram classes =====
// ===============================

check('same-finger bigrams and their pinky and ring shares', () => {
	// Left pinky, left ring, left middle, right ring, right pinky, left index.
	pairCounts('qa', { sfb: 1, psfb: 1 });
	pairCounts('ws', { sfb: 1, rsfb: 1 });
	pairCounts('ed', { sfb: 1 });
	pairCounts('ol', { sfb: 1, rsfb: 1 });
	pairCounts('p;', { sfb: 1, psfb: 1 });
	pairCounts('rf', { sfb: 1 });
});

check('a repeated character is not a same-finger bigram', () => {
	// « jj » also has « space j » two rows below j, which the letter rows exclude.
	pairCounts('ss', {});
	pairCounts('jj', {});
});

check('scissors are two rows apart, wide from two columns', () => {
	pairCounts('ex', { scissors: 1 });
	pairCounts('qc', { wide_scissors: 1 });
	// Pinky and ring, both orders and both hands: scissors and pinky-ring.
	pairCounts('qx', { scissors: 1, prscissors: 1 });
	pairCounts('wz', { scissors: 1, prscissors: 1 });
	pairCounts('o/', { scissors: 1, prscissors: 1 });
	pairCounts('p.', { scissors: 1, prscissors: 1 });
	// Across the hands, or on one row, nothing.
	pairCounts('em', {});
	pairCounts('qp', {});
	pairCounts('as', {});
});

check('the order of the two keys changes neither the hand nor the class', () => {
	// The bottom row first.
	pairCounts('xe', { scissors: 1 });
	// From the right hand to the left.
	pairCounts('me', {});
	// The last left column with the first right one, two rows apart.
	pairCounts('tn', {});
	pairCounts('nt', {});
});

check('pinky-ring scissors start at one row', () => {
	pairCounts('qs', { prscissors: 1 });
	pairCounts('sq', { prscissors: 1 });
	pairCounts('o;', { prscissors: 1 });
	// One row apart on other fingers is nothing.
	pairCounts('ef', {});
});

check('lateral stretches: inner index with middle counts one, with ring half', () => {
	for (const word of ['gd', 'dg', 'hk', 'kh']) pairCounts(word, { lsb: 1 });
	for (const word of ['gs', 'sg', 'hl', 'lh']) pairCounts(word, { lsb: 0.5 });
	// Columns 4 and 3 stretch nothing.
	pairCounts('fd', {});
});

check('a bigram with a character the layout lacks is skipped', () => {
	pairCounts('q9', {});
	pairCounts('9a', {});
});

// =============================================
// ======= 3/ Skipgrams, effort and cells ======
// =============================================

check('same-finger skipgrams: one finger on two rows around another finger', () => {
	// 4 characters per word (3 and the space), one skipgram.
	for (const word of ['qsa', 'asq', 'qsz', 'q9a'])
		near(parts(`${word} `.repeat(OFTEN)).sfs, 25, word);
	// Same row, the same key, the middle on that finger, or an end unknown.
	for (const word of ['dsd', 'qsq', 'rfv', '9sa', 'as9'])
		near(parts(`${word} `.repeat(OFTEN)).sfs, 0, word);
});

check('effort: each character, again in every trigram seen more than 30 times', () => {
	// « as »: a costs 2, s and the space 0; 3 characters per word. Thirty words
	// drop both trigrams (2/3), thirty-one keep « _as » and « as_ » (6/3).
	near(parts('as '.repeat(OFTEN - 1)).effort, 2 / 3, 'below the threshold');
	near(parts('as '.repeat(OFTEN)).effort, 2, 'above the threshold');
});

check('a character on two cells takes the later one of the grid', () => {
	// Q (effort 3) then Z (effort 6): the word « a » costs 6 as a letter and 6
	// in « space a space », over 2 characters.
	const got = parts('a '.repeat(OFTEN), layoutOf({ KeyQ: 'a', KeyZ: 'a' }));
	near(got.effort, 6, 'effort');
});

check('a cell that is not one character types nothing', () => {
	const layout = layoutOf({ KeyA: 'th', KeyS: { dead: 'x' }, KeyD: null, KeyF: ' ' });
	const got = parts('a th s '.repeat(OFTEN), layout);
	near(got.effort, 0, 'effort');
	assert.equal(got.vowels, 0);
});

check('an empty corpus gives zeros, not NaN', () => {
	const got = parts('');
	for (const metric of [...PAIR_METRICS, 'sfs', 'effort', 'vowels'])
		assert.equal(got[metric], 0, metric);
});

// ====================================
// ======= 4/ Hands and vowels ========
// ====================================

check('hand balance is the gap between the hands over the letter rows', () => {
	// g is the last left column, h the first right one. 3 left, 1 right: 75 and
	// 25. The space and an unknown character are on neither.
	near(parts('ggg h 9').hand_balance, 50, 'balance');
	near(parts('gggg').hand_balance, 100, 'one hand');
	near(parts('gh').hand_balance, 0, 'even');
	// The bottom row is a letter row too.
	near(parts('zzzj').hand_balance, 50, 'bottom row');
});

check('vowels: the number of vowels on the hand with fewer', () => {
	// a and e left; i, o, u right.
	assert.equal(parts('aeiou').vowels, 2);
	// Counted once each, however often, and only vowels.
	assert.equal(parts('aaaa i qqq 9').vowels, 1);
	assert.equal(parts('ae qp').vowels, 0);
	// a on the last left column, e on the first right one.
	assert.equal(parts('ae', layoutOf({ KeyG: 'a', KeyH: 'e' })).vowels, 1);
	// A vowel the layout lacks sits on no hand.
	assert.equal(parts('ai', layoutOf({ KeyA: 'a' })).vowels, 0);
});

// ===========================
// ======= 5/ The score ======
// ===========================

// Weights and floors as the documentation gives them.
const TERMS = {
	sfb: [4, 0.3],
	effort: [4, 0],
	psfb: [0.7, 0],
	rsfb: [0.3, 0],
	scissors: [0.8, 0],
	prscissors: [0.8, 0.2],
	wide_scissors: [0.5, 0.05],
	lsb: [0.5, 0.12],
	sfs: [0.2, 0]
};

check('the score sums each term above its floor, lower is better', () => {
	// The second text has no scissors: their negative differences count as 0.
	for (const text of ['qsa qx qc gd ws aeiou '.repeat(OFTEN), 'jjj kkk']) {
		const result = S.score('cyanophage', QWERTY, E.ngramsFromText(text));
		let expected = 3 * result.parts.vowels + Math.max(0, (result.parts.hand_balance - 1) * 0.7);
		for (const [name, [weight, floor]] of Object.entries(TERMS))
			expected += Math.max(0, (result.parts[name] - floor) * weight);
		near(result.value, expected, text.slice(0, 8));
		assert.equal(result.better, 'lower');
	}
});

check('the vowels term alone is not clamped at its floor', () => {
	const fresh = loadAnalysis({
		change: (data) => {
			const { terms } = data.analysers.cyanophage.model;
			for (const term of Object.values(terms)) term.weight = 0;
			terms.vowels = { weight: 3, min: 2, clamp: false };
			terms.sfb = { weight: 1, min: 50, clamp: true };
		}
	});
	// No vowel and no same-finger bigram: (0 - 2) * 3, and sfb clamped to 0.
	const result = fresh.scores.score('cyanophage', QWERTY, fresh.engine.ngramsFromText('jk'));
	near(result.value, -6, 'value');
});

// ====================================
// ======= 6/ Custom fingering ========
// ====================================

/**
 * @param {object} fingers - Physical key to finger id.
 * @param {string} [keyboard] - Board.
 * @returns {object} score() options with the user's finger model.
 */
function custom(fingers, keyboard = 'iso') {
	return { keyboard, fingering: 'custom', profile: { fingers } };
}

check('custom fingering moves a key to the user finger', () => {
	pairCounts('aw', { sfb: 1, psfb: 1 }, QWERTY, custom({ KeyW: 'lp' }));
	// The official score keeps its own fingering with the same profile.
	pairCounts('aw', { prscissors: 1 }, QWERTY, { profile: { fingers: { KeyW: 'lp' } } });
});

check('two fingers of one column two rows apart are no scissors', () => {
	pairCounts('qz', { prscissors: 1 }, QWERTY, custom({ KeyZ: 'lr' }));
});

check('a key the user board lacks keeps its own finger', () => {
	// ANSI has no IntlBackslash: it stays the left pinky, as q.
	const layout = layoutOf({ KeyQ: 'q', IntlBackslash: 'a' });
	pairCounts('qa', { sfb: 1, psfb: 1 }, layout, custom({}, 'ansi'));
});

check('a key given to the right thumb shares the space finger, off the letter rows', () => {
	const options = custom({ KeyQ: 'rt' });
	// « q space » is same-finger; « s q » and « space s » are not.
	pairCounts('sq', { sfb: 1 }, QWERTY, options);
	// The space is below the letter rows: no skipgram with it.
	near(parts('qs '.repeat(OFTEN), QWERTY, options).sfs, 0, 'sfs ending on space');
	near(parts('sq '.repeat(OFTEN), QWERTY, options).sfs, 0, 'sfs starting on space');
});
