// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_classes.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer's Trigram Classes
 * DESCRIPTION:
 * Every triple of the ten fingers, typed on one key per finger, falls in the
 * class its definition gives and scores that class's
 * weight alone.
 *
 * WHAT IS CHECKED:
 * 1. The class of the 1000 triples, thumbs included, through the shares and
 *    through a weight of its own for each class.
 * 2. The shipped weights score nothing for a same-finger pair or a thumb.
 * 3. A triple with a character the layout lacks counts in the total only.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');

const check = createChecks('analysers: oxeylyzer_classes');

// A weight of its own for every class, the ones Oxeylyzer leaves unweighted
// included, so that the score alone names the class of a triple. Two decimals:
// Oxeylyzer keeps the hundredths.
const WEIGHTS = {
	inrolls: 1.25,
	outrolls: 2.25,
	onehands: 3.25,
	alternates: 4.25,
	alternates_sfs: 5.25,
	redirects: 6.25,
	redirects_sfs: 7.25,
	bad_redirects: 8.25,
	bad_redirects_sfs: 9.25,
	sft: 10.25,
	bad_sfb: 11.25,
	sfb: 12.25,
	thumb: 13.25
};
const SHARED_CLASSES = Object.keys(WEIGHTS).slice(0, 9);
const weighted = loadAnalysis({
	change(data) {
		Object.assign(data.analysers.oxeylyzer.model.weights, WEIGHTS);
	}
});
const shipped = loadAnalysis();

// ==================================
// ======= 1/ A key per finger =======
// ==================================

const KEYS = [
	{ char: 'a', code: 'KeyA', hand: 'left', rank: 0 },
	{ char: 's', code: 'KeyS', hand: 'left', rank: 1 },
	{ char: 'd', code: 'KeyD', hand: 'left', rank: 2 },
	{ char: 'f', code: 'KeyF', hand: 'left', rank: 3 },
	{ char: 'g', code: 'KeyG', hand: 'left', rank: 'thumb' },
	{ char: 'h', code: 'KeyH', hand: 'right', rank: 'thumb' },
	{ char: 'j', code: 'KeyJ', hand: 'right', rank: 3 },
	{ char: 'k', code: 'KeyK', hand: 'right', rank: 2 },
	{ char: 'l', code: 'KeyL', hand: 'right', rank: 1 },
	{ char: ';', code: 'Semicolon', hand: 'right', rank: 0 }
];
const LAYOUT = {
	id: 'one_key_per_finger',
	rows: Object.fromEntries(KEYS.map(({ char, code }) => [code, [char, null, null, null]]))
};
// Oxeylyzer's block has no thumb key: a user's model puts one under each.
const OPTIONS = {
	fingering: 'custom',
	profile: { fingers: { KeyG: 'lt', KeyH: 'rt' } }
};
const INDEX_RANK = 3;

/** The class of three keys, a rank being the distance from the pinky. */
function classOf(first, second, third) {
	const ranks = [first.rank, second.rank, third.rank];
	if (ranks.includes('thumb')) return 'thumb';
	const same = (a, b) => a.char === b.char;
	const hands = new Set([first.hand, second.hand, third.hand]);
	if (hands.size === 1) {
		if (same(first, second) && same(second, third)) return 'sft';
		if (same(first, second) || same(second, third)) return 'bad_sfb';
		const inward = ranks[1] > ranks[0];
		if (inward === ranks[2] > ranks[1]) return 'onehands';
		// The direction changes; bad when no index takes part.
		return (
			(ranks.includes(INDEX_RANK) ? 'redirects' : 'bad_redirects') +
			(same(first, third) ? '_sfs' : '')
		);
	}
	if (first.hand === third.hand) return same(first, third) ? 'alternates_sfs' : 'alternates';
	// Two keys in a row on one hand, the third on the other.
	const [from, to] = first.hand === second.hand ? [first, second] : [second, third];
	if (same(from, to)) return 'sfb';
	return to.rank > from.rank ? 'inrolls' : 'outrolls';
}

/** One trigram met once in a text of one character: a share is 0 or 100 %. */
const once = (trigram) => ({ chars: { a: 1 }, bigrams: {}, trigrams: { [trigram]: 1 } });

// ===================================
// ======= 2/ The 1000 triples =======
// ===================================

check('each triple of fingers is in its class and scores its weight', () => {
	for (const first of KEYS)
		for (const second of KEYS)
			for (const third of KEYS) {
				const trigram = first.char + second.char + third.char;
				const expected = classOf(first, second, third);
				const { value, parts } = weighted.scores.score('oxeylyzer', LAYOUT, once(trigram), OPTIONS);
				assert.equal(value, WEIGHTS[expected], `${trigram}, ${expected}`);
				for (const name of SHARED_CLASSES)
					assert.equal(parts[name], name === expected ? 100 : 0, `${name} of ${trigram}`);
			}
});

check('Oxeylyzer weighs neither same-finger pairs nor thumbs', () => {
	const value = (trigram) =>
		shipped.scores.score('oxeylyzer', LAYOUT, once(trigram), OPTIONS).value;
	// sft, bad sfb, sfb, thumb.
	for (const trigram of ['aaa', 'aas', 'aaj', 'agj']) assert.equal(value(trigram), 0, trigram);
	// An inroll weighs 2.5, a bad redirect -4.9.
	assert.equal(value('asj'), 2.5);
	assert.equal(value('asd'), 0.9);
	assert.equal(value('sad'), -4.9);
});

check('shares are of every trigram, typed or not', () => {
	// « asj » 3 times, « a1j » once: « 1 » is kept, but outside the letter block.
	const tables = { chars: { a: 1 }, bigrams: {}, trigrams: { asj: 3, a1j: 1 } };
	const { value, parts } = shipped.scores.score('oxeylyzer', LAYOUT, tables);
	assert.equal(parts.inrolls, 75);
	assert.equal(value, 3 * 2.5);
	assert.equal(parts.alternates + parts.outrolls, 0);
});
