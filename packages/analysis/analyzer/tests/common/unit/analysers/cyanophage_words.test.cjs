// packages/analysis/analyzer/tests/common/unit/analysers/cyanophage_words.test.cjs

/**
 * ==============================================================================
 * MODULE: Cyanophage Optimiser Word List
 * DESCRIPTION:
 * The Cyanophage optimiser reads a list of words, each counted as « word » with
 * a space on both sides, halves the space's count and drops the trigrams seen
 * 30 times or fewer (analyser scores documentation, « Cyanophage
 * optimiser », Corpus). The scorer reads the same counts from n-gram tables.
 *
 * WHAT IS CHECKED:
 * 1. A brute-force reading of the text as that word list gives the same effort,
 *    same-finger and skipgram shares, with and without the threshold.
 * 2. Words are lower-cased (one code point per character) and split at every
 *    white space; a trigram seen exactly 30 times is dropped.
 * 3. The space counts once per word, one-character words included.
 * 4. A table whose bigrams outnumber its characters adds no negative count.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { TOLERANCE } = require('../lib/analysis_scores_layouts.cjs');

const check = createChecks('analysers: cyanophage_words');

const THRESHOLD = 30;
// The space's effort in the runs that watch how often it is counted.
const SPACE_EFFORT = 1000;

// Physical key, character, finger (1 to 10) and grid effort of the keys used.
const KEYS = [
	['KeyQ', 'a', 1, 3],
	['KeyZ', 'b', 1, 6],
	['KeyW', 'c', 2, 2],
	['KeyE', 'd', 3, 1],
	['KeyT', 'e', 4, 2],
	['BracketLeft', 'i̇', 10, 7],
	['Quote', 'İ', 10, 6]
];

// ===========================
// ======= 1/ Helpers ========
// ===========================

const loaded = loadAnalysis();

const LAYOUT = {
	id: 'test',
	rows: Object.fromEntries(
		KEYS.filter(([, char]) => Array.from(char).length === 1).map(([code, char]) => [
			code,
			[char, null, null, null]
		])
	)
};
const EFFORT = new Map(KEYS.map(([, char, , effort]) => [char, effort]));
const FINGER = new Map(KEYS.map(([, char, finger]) => [char, finger]));
// The rows of those keys on the 3 x 12 matrix.
const ROW = new Map([
	['a', 0],
	['b', 2],
	['c', 0],
	['d', 0],
	['e', 0],
	['İ', 1]
]);

/**
 * An analysis whose threshold and space effort a test sets; one is enough, as
 * the scorer reads the data at each score.
 * @param {number} [min] - Trigrams seen this often or less are dropped.
 * @returns {object} From loadAnalysis.
 */
function analysis(min = THRESHOLD) {
	const { model } = loaded.data.analysers.cyanophage;
	model.trigram_min_count = min;
	model.space.effort = SPACE_EFFORT;
	return loaded;
}

const effortOf = (c) => (c === ' ' ? SPACE_EFFORT : EFFORT.get(c) || 0);
const sameFinger = (x, y) => FINGER.has(x) && FINGER.get(x) === FINGER.get(y);
/** A small letter, kept when it is several code points. */
const lower = (c) => {
	const l = c.toLowerCase();
	return Array.from(l).length === 1 ? l : c;
};

/** Every run of `size` characters of a word between its two spaces. */
const runsOf = (chars, size) => {
	const spaced = [' ', ...chars, ' '];
	return spaced.slice(size - 1).map((c, i) => spaced.slice(i, i + size));
};

/** Whether a trigram is a skipgram on one finger: its ends on two rows of it, another finger between. */
const isSkipgram = ([x, y, z]) =>
	sameFinger(x, z) && FINGER.get(y) !== FINGER.get(x) && ROW.get(x) !== ROW.get(z);

/**
 * The documented reading of a text, word by word.
 * @param {string} text - Corpus.
 * @param {number} min - Trigram threshold.
 * @returns {{effort: number, sfb: number, sfs: number}} The metrics.
 */
function oracle(text, min) {
	const words = text.split(/\s+/u).filter(Boolean);
	const trigrams = new Map();
	let length = 0;
	let effort = 0;
	let sfb = 0;
	let sfs = 0;
	for (const word of words) {
		const chars = Array.from(word, lower);
		length += chars.length + 1;
		// Two spaces per word, halved.
		for (const c of [...chars, ' ']) effort += effortOf(c);
		sfb += runsOf(chars, 2).filter(([x, y]) => x !== y && sameFinger(x, y)).length;
		for (const run of runsOf(chars, 3)) {
			const t = run.join('');
			trigrams.set(t, (trigrams.get(t) || 0) + 1);
		}
	}
	for (const [t, n] of trigrams) {
		if (n <= min) continue;
		const run = Array.from(t);
		for (const c of run) effort += effortOf(c) * n;
		if (isSkipgram(run)) sfs += n;
	}
	return { effort: effort / length, sfb: (100 * sfb) / length, sfs: (100 * sfs) / length };
}

/**
 * Asserts the scorer's metrics against the oracle's on one text.
 * @param {string} text - Corpus.
 * @param {number} min - Trigram threshold.
 */
function compare(text, min) {
	const { engine, scores } = analysis(min);
	const got = scores.score('cyanophage', LAYOUT, engine.ngramsFromText(text)).parts;
	const expected = oracle(text, min);
	for (const metric of ['effort', 'sfb', 'sfs'])
		assert.ok(
			Math.abs(got[metric] - expected[metric]) < TOLERANCE,
			`${JSON.stringify(text.slice(0, 40))} min ${min} ${metric}: ${got[metric]}, expected ${expected[metric]}`
		);
}

// ==============================
// ======= 2/ Word list =========
// ==============================

// One-character words, words that repeat a character, words starting, ending
// and surrounding the same one, several kinds of white space, unknown letters.
const TEXT =
	'a b a ab ba aba acb bca aaa d de ded  cab\tbac\nabacab\r\ne\u00a0a\u2009b z9 AbAcA ea';

check('the counts of the word list, without a threshold', () => {
	compare(TEXT, 0);
	compare('a', 0);
	compare('aaaa aa a', 0);
});

check('the counts of the word list, above a threshold', () => {
	// Each trigram of « acb » is seen 31 times, those of « bda » 30 times.
	compare(`${'acb '.repeat(THRESHOLD + 1)}${'bda '.repeat(THRESHOLD)}`, THRESHOLD);
	compare(`${TEXT} `.repeat(9), THRESHOLD);
	// Three characters around a space are no trigram of a word.
	compare('a b '.repeat(THRESHOLD + 10), THRESHOLD);
});

check('a character whose lower case is two code points keeps itself', () => {
	// « İ » stays on its own key (effort 6), not the key of « i̇ ».
	compare('İ a İ', 0);
});

check('upper case is read as lower case, adding its counts', () => {
	compare('A a AB ab Ab', 0);
});

// ======================================
// ======= 3/ Inconsistent tables =======
// ======================================

check('a table whose bigrams outnumber its characters adds no negative word', () => {
	const { engine, scores } = analysis();
	// « ab » five times but a three times and b once: no word can start with b
	// or end with a, so those two space bigrams are absent, not negative.
	const tables = engine.prepareNgrams({
		chars: { a: 3, b: 1, g: 10, d: 10 },
		bigrams: { ab: 5, gd: 9 }
	});
	const layout = {
		id: 'test',
		rows: {
			KeyQ: ['a', null, null, null],
			KeyZ: ['b', null, null, null],
			KeyG: ['g', null, null, null],
			KeyD: ['d', null, null, null]
		}
	};
	// a and b on the space's thumb: « ab » (5), « a_ » none, « _a » 3, « b_ » 1
	// and « _b » none are same-finger, 9 in all, as many as the 9 stretches.
	const options = { fingering: 'custom', profile: { fingers: { KeyQ: 'rt', KeyZ: 'rt' } } };
	const got = scores.score('cyanophage', layout, tables, options).parts;
	assert.ok(got.lsb > 0);
	assert.ok(Math.abs(got.sfb - got.lsb) < TOLERANCE, `sfb ${got.sfb}, lsb ${got.lsb}`);
});
