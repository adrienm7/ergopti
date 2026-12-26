// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_tables.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer's Token Counts From N-Gram Tables
 * DESCRIPTION:
 * Oxeylyzer's token pairs, triples and totals rebuilt from the character tables
 * of a text must score what the text's own line of tokens scores, counted here
 * token by token: Shift tokens between, skipgrams
 * across a dropped character, each count saved as a share and read back.
 *
 * WHAT IS CHECKED:
 * 1. Texts whose dropped characters stand alone: every total is exact.
 * 2. The same texts with their own counts, skipgrams of three gaps included.
 * 3. Runs of dropped characters: Shift carried by the trigrams' chain, exactly
 *    when it settles, in shares when it branches.
 * 4. Tables that do not hold together keep finite counts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { closeWithin, multiplied, randomNumbers } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: oxeylyzer_tables');

// A model whose arithmetic is exact in binary: a same-finger pair weighs 8,
// each skipgram gap half the one before, fingers are equally strong and
// stretches are off (the key pairs' own test has them).
const SAME_FINGER = -8;
const GAP_DECAY = 1 / 2;
const { engine, scores, data } = loadAnalysis({
	change(generated) {
		const { model } = generated.analysers.oxeylyzer;
		Object.assign(model.weights, {
			sfbs: SAME_FINGER,
			sfs: SAME_FINGER * GAP_DECAY,
			stretches: 0
		});
		for (const finger of Object.keys(model.finger_weights))
			model.finger_weights[finger] = model.max_finger_weight;
	}
});

const close = closeWithin(1e-12);

// ===============================
// ======= 1/ The layout =========
// ===============================

// The left middle and right index columns on an ortho grid, where two keys of a
// column are one or two keys apart, and a left ring key.
const KEYS = {
	e: { code: 'KeyE', y: 0, finger: 'middle' },
	d: { code: 'KeyD', y: 1, finger: 'middle' },
	c: { code: 'KeyC', y: 2, finger: 'middle' },
	s: { code: 'KeyS', y: 1, finger: 'ring' },
	u: { code: 'KeyU', y: 0, finger: 'right' },
	j: { code: 'KeyJ', y: 1, finger: 'right' },
	m: { code: 'KeyM', y: 2, finger: 'right' }
};
const LAYOUT = {
	id: 'three_fingers',
	rows: Object.fromEntries(
		Object.entries(KEYS).map(([char, { code }]) => [code, [char, null, null, null]])
	)
};
const ORTHO = { keyboard: 'ortho' };

// The classes three fingers can make, by the fingers that make them, with
// Oxeylyzer's weights in hundredths.
const CLASS_OF = {
	'ring middle right': 'inrolls',
	'right ring middle': 'inrolls',
	'middle ring right': 'outrolls',
	'right middle ring': 'outrolls',
	'ring right middle': 'alternates',
	'middle right ring': 'alternates',
	'ring right ring': 'alternates_sfs',
	'middle right middle': 'alternates_sfs',
	'right ring right': 'alternates_sfs',
	'right middle right': 'alternates_sfs',
	'ring middle ring': 'bad_redirects_sfs',
	'middle ring middle': 'bad_redirects_sfs'
};
const HUNDREDTHS = {
	inrolls: 250,
	outrolls: 240,
	alternates: 40,
	alternates_sfs: 10,
	bad_redirects_sfs: -550
};

// ==================================
// ======= 2/ Counting tokens =======
// ==================================

const SHIFT = 'Shift';
const GAP = 'gap';
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';

/** The line of tokens of a text of letters and dropped characters. */
function tokenLine(text) {
	const line = [];
	let shiftHeld = false;
	for (const char of text) {
		const token = char.toLowerCase();
		if (!LETTERS.includes(token)) {
			line.push(GAP);
			continue;
		}
		const shifted = char !== token;
		if (shifted && !shiftHeld) line.push(SHIFT);
		shiftHeld = shifted;
		line.push(token);
	}
	return line;
}

/** The groups of tokens at some offsets: every one, and those without Shift. */
function groups(line, offsets) {
	const counts = {};
	let total = 0;
	for (let i = 0; i + offsets.at(-1) < line.length; i++) {
		const tokens = offsets.map((offset) => line[i + offset]);
		if (tokens.includes(GAP)) continue;
		total += 1;
		if (tokens.includes(SHIFT)) continue;
		const key = tokens.join('');
		counts[key] = (counts[key] || 0) + 1;
	}
	return { counts, total };
}

/** A count saved as a percentage of its table and read back as an integer. */
function savedAndRead(n, total) {
	const saved = n / (total / 100);
	return Math.trunc((saved / 100) * total);
}
const readBack = ({ counts, total }) =>
	Object.fromEntries(Object.entries(counts).map(([key, n]) => [key, savedAndRead(n, total)]));

/** What Oxeylyzer counts of a text; skipgrams as a table can tell, or its own. */
function countTokens(text, { own }) {
	const line = tokenLine(text);
	const bigrams = groups(line, [0, 1]);
	const trigrams = groups(line, [0, 1, 2]);
	const skips = [2, 3, 4].map((offset) => groups(line, [0, offset]));
	return {
		chars: line.filter((token) => token !== GAP).length,
		bigrams: readBack(bigrams),
		bigramTotal: bigrams.total,
		trigrams: readBack(trigrams),
		trigramTotal: trigrams.total,
		// Tables know the first gap only, and it stands for the two others.
		skips: own ? skips.map(readBack) : skips.map(() => skips[0].counts)
	};
}

/** Oxeylyzer's parts and score of counted tokens on the layout. */
function scoreTokens(counts) {
	const chars = Object.keys(KEYS);
	let sameFinger = 0;
	let speed = 0;
	for (const a of chars)
		for (const b of chars) {
			if (a === b || KEYS[a].finger !== KEYS[b].finger) continue;
			const pairs = counts.bigrams[a + b] || 0;
			const mixed = counts.skips.reduce(
				(sum, skip, i) => sum + (skip[a + b] || 0) * GAP_DECAY ** (i + 1),
				pairs
			);
			sameFinger += pairs;
			speed += Math.trunc(SAME_FINGER * mixed) * 100 * Math.abs(KEYS[a].y - KEYS[b].y);
		}
	const classes = Object.fromEntries(Object.keys(HUNDREDTHS).map((name) => [name, 0]));
	for (const [trigram, n] of Object.entries(counts.trigrams)) {
		const name = CLASS_OF[Array.from(trigram, (char) => KEYS[char]?.finger).join(' ')];
		if (name) classes[name] += n;
	}
	let total = speed;
	const parts = {
		sfb_pct: (100 * sameFinger) / counts.bigramTotal,
		finger_speed: speed / counts.bigramTotal / 10
	};
	for (const [name, n] of Object.entries(classes)) {
		parts[name] = counts.trigramTotal > 0 ? (100 * n) / counts.trigramTotal : 0;
		total += HUNDREDTHS[name] * n;
	}
	return { parts, value: total / counts.chars / 100 };
}

/** Scores tables and compares every part with the counted tokens' ones. */
function checkScore(tables, counts, what) {
	const got = scores.score('oxeylyzer', LAYOUT, tables, ORTHO);
	const expected = scoreTokens(counts);
	for (const [part, value] of Object.entries(expected.parts))
		close(got.parts[part], value, `${what} ${part}`);
	close(got.value, expected.value, `${what} value`);
}

// ======================================
// ======= 3/ Whole and exact texts ======
// ======================================

/**
 * A text where a dropped character always stands between two kept ones, one
 * kind after a capital and another after a small letter: a pair of characters
 * then tells whether Shift is held, and the tables know every total.
 */
function textOfLoneGaps(length, seed) {
	const small = 'edcsujmx';
	const draw = randomNumbers(seed);
	const next = (choices) => choices[Math.floor((draw() / 2 ** 31) * choices.length)];
	let text = '';
	while (text.length < length) {
		const capital = next([true, false]);
		text += capital ? next(small).toUpperCase() : next(small);
		if (next([true, false, false, false])) text += next(capital ? ' \n' : 'é\t');
	}
	return `${text}e`;
}

check('tables give the counts of a text whose dropped characters stand alone', () => {
	for (const text of [
		'ed',
		'dEd',
		'A Dog ran',
		'sEd Sej mUj',
		'E D\nc ed\tDej',
		textOfLoneGaps(700, 3),
		textOfLoneGaps(701, 8)
	])
		checkScore(engine.ngramsFromText(text), countTokens(text, { own: false }), text.slice(0, 20));
});

check("a text's own counts bring its skipgrams of every gap", () => {
	for (const text of ['ed', 'dEd', 'e xd xxe', textOfLoneGaps(700, 5)]) {
		const tables = { ...engine.ngramsFromText(text), analysers: scores.textTables(text) };
		checkScore(tables, countTokens(text, { own: true }), text.slice(0, 20));
	}
});

check("another analyser's counts leave the tables to stand for the text", () => {
	const text = textOfLoneGaps(300, 21);
	const { genkey } = scores.textTables(text);
	checkScore(
		{ ...engine.ngramsFromText(text), analysers: { genkey } },
		countTokens(text, { own: false }),
		'genkey only'
	);
});

check('an n-gram split between the main tables and the breaks counts once', () => {
	// Half of each pair and triple on either side: the counts of the text. In the
	// second, « D » follows a held Shift one time in four.
	for (const text of [textOfLoneGaps(500, 13), 'E De De De Ded'.repeat(8)]) {
		const { chars, bigrams, trigrams, breaks } = engine.ngramsFromText(text);
		const pairs = multiplied({ ...bigrams, ...breaks.bigrams }, 1 / 2);
		const triples = multiplied({ ...trigrams, ...breaks.trigrams }, 1 / 2);
		checkScore(
			{
				chars,
				bigrams: pairs,
				trigrams: triples,
				breaks: { chars: breaks.chars, bigrams: pairs, trigrams: triples }
			},
			countTokens(text, { own: false }),
			text.slice(0, 20)
		);
	}
});

// ==========================================
// ======= 4/ Runs of dropped characters =====
// ==========================================

check('Shift is held across a run of dropped characters', () => {
	// Each pair of dropped characters follows one case only: the chain knows it.
	for (const text of ['Ed\n\nDec', 'edE  DEsj', 'ed  Dej', 'E\n\t DEj', 'edcE\r\n\r\nD ed'])
		checkScore(
			engine.ngramsFromText(text),
			countTokens(text.replaceAll('\r\n', '\n'), { own: false }),
			text
		);
});

check('Shift settles across a run that loops on itself, whatever the unit', () => {
	// Five spaces: each « ␣␣ » is followed by « ␣␣ » three times out of four, so
	// the share grows towards 1 by steps. Per line, the tokens are ⇑ E D d c: the
	// second capital writes no Shift. The only same-finger tokens the layout
	// sees are « d » and « c » across the last space (1/2 + 1/4 + 1/8 of 8).
	const LINES = 1000;
	const { model } = data.analysers.oxeylyzer;
	const { sfbs, sfs } = model.weights;
	const cut = engine.ngramsFromText('E     Dd c\n'.repeat(LINES));
	const SETTLED = 1e-11;
	// Counts in millionths of their unit, and weights as much larger, give the
	// same whole numbers: how far the share settles must not depend on the unit.
	for (const unit of [1, 2 ** -20]) {
		Object.assign(model.weights, { sfbs: sfbs / unit, sfs: sfs / unit });
		const tables = {
			chars: multiplied(cut.chars, unit),
			bigrams: multiplied(cut.bigrams, unit),
			trigrams: multiplied(cut.trigrams, unit)
		};
		const { value } = scores.score('oxeylyzer', LAYOUT, tables, ORTHO);
		const perCharacter = value * unit;
		assert.ok(Math.abs(perCharacter - -7 / 5) < SETTLED, `${perCharacter}, expected ${-7 / 5}`);
	}
	Object.assign(model.weights, { sfbs, sfs });
});

check('a share that has settled gives a whole total, read back exactly', () => {
	// Four spaces, always after a capital: the share comes within a rounding of
	// 1, so the totals are the text's own and its counts lose what they lose.
	const LINES = 59;
	const text = `${'eDeDeDeDeDE    Dcjd\n'.repeat(LINES)}cj`;
	const counts = countTokens(text, { own: false });
	// « cj » is met 60 times among 1063 pairs, and read back as 59.
	assert.equal(counts.bigrams.cj, 59);
	checkScore(engine.ngramsFromText(text), counts, 'settled');
});

/** A count's mean over the 64 totals on each side of the nearest whole one. */
function meanRead(n, total) {
	const around = Array.from({ length: 129 }, (_, i) => Math.round(total) - 64 + i);
	return around.reduce((sum, T) => sum + savedAndRead(n, T), 0) / around.length;
}

check('a run met after both cases holds Shift for a share of them', () => {
	// « ␣␣ » comes once after « e » and once after « E », so it holds Shift half
	// the time and so does the only « ␣D ». By hand, per line of text:
	//   tokens    e, d, ⇑, E, D, c, j, d, and half a ⇑ before D: 8.5
	//   pairs     d⇑, ⇑E, Dc, cj, jd, and half a ⇑D: 5.5
	//   triples   d⇑E, Dcj, cjd, and half a ⇑Dc: 3.5
	//   skipgrams dE across Shift, Dj, cd, and half a ⇑c
	const LINES = 393;
	const text = 'e  dE  Dcjd';
	const cut = engine.ngramsFromText(text);
	const tables = {
		chars: multiplied(cut.chars, LINES),
		bigrams: multiplied(cut.bigrams, LINES),
		trigrams: multiplied(cut.trigrams, LINES)
	};
	const bigramTotal = 5.5 * LINES;
	const trigramTotal = 3.5 * LINES;
	// Neither total is whole: a count loses its mean loss.
	const pair = meanRead(LINES, bigramTotal);
	const triple = meanRead(LINES, trigramTotal);
	// This many lines lose a count at both ends of the window, which are in it.
	for (const end of [-64, 64])
		assert.equal(savedAndRead(LINES, Math.round(bigramTotal) + end), LINES - 1);
	const skip = { de: LINES, dj: LINES, cd: LINES };
	checkScore(
		tables,
		{
			chars: 8.5 * LINES,
			bigrams: { dc: pair, cj: pair, jd: pair },
			bigramTotal,
			trigrams: { dcj: triple, cjd: triple },
			trigramTotal,
			skips: [skip, skip, skip]
		},
		'branching run'
	);
});

// =========================================
// ======= 5/ Tables that do not agree ======
// =========================================

check('more pairs of capitals than capitals leave no negative Shift', () => {
	// Two « E » but three « EE »: each of them holds Shift, 2 - 3 tokens. The
	// characters stay the two counted, and the pairs the four counted.
	const { value, parts } = scores.score(
		'oxeylyzer',
		LAYOUT,
		{ chars: { E: 2 }, bigrams: { EE: 3, ed: 1 } },
		ORTHO
	);
	assert.equal(parts.sfb_pct, 100 / 4);
	assert.equal(value, (SAME_FINGER * 100) / 2 / 100);
});

check('more triples than pairs after a capital start no negative run', () => {
	// « jEs » three times, « Es » once: the capital writes Shift inside the
	// three triples (j⇑E and ⇑Es, 6 triples); no run starts on it, and the
	// « Es » the pairs lack are not taken off. « jes » is met three times more.
	const { parts } = scores.score(
		'oxeylyzer',
		LAYOUT,
		{
			chars: { j: 6, E: 3, e: 3, s: 6 },
			bigrams: { jE: 3, Es: 1, je: 3, es: 3 },
			trigrams: { jEs: 3, jes: 3 }
		},
		ORTHO
	);
	// « jes »: right, middle, ring, an outroll.
	assert.equal(parts.outrolls, (100 * 3) / 9);
});

check('a total a quarter of a count off is an estimate, however large', () => {
	// 250 billion pairs and a quarter: the total is not whole, so the one « dc »
	// loses its mean loss, not the loss of the nearest whole total (none).
	const total = 250e9 + 0.25;
	assert.equal(savedAndRead(1, 250e9), 1);
	const { parts } = scores.score(
		'oxeylyzer',
		LAYOUT,
		{ chars: { d: 1 }, bigrams: { dc: 1, xx: total - 1 } },
		ORTHO
	);
	close(parts.sfb_pct * total, 100 * meanRead(1, total), 'pairs');
});

check("a text's counts without a total are read as they are", () => {
	// Counts that came with an empty total have no share to be saved as: the
	// four « ed » stay four, over the two characters counted.
	const { value, parts } = scores.score(
		'oxeylyzer',
		LAYOUT,
		{
			chars: { e: 1, d: 1 },
			bigrams: { ed: 1 },
			analysers: {
				oxeylyzer: {
					chars: 2,
					bigrams: { ed: 4 },
					skipgrams: [{}, {}, {}],
					totals: { bigrams: 0, skipgrams: [0, 0, 0], trigrams: 0 }
				}
			}
		},
		ORTHO
	);
	assert.equal(value, (4 * SAME_FINGER * 100) / 2 / 100);
	assert.equal(parts.sfb_pct, 0);
});
