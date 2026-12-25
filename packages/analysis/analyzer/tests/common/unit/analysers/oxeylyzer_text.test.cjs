// packages/analysis/analyzer/tests/common/unit/analysers/oxeylyzer_text.test.cjs

/**
 * ==============================================================================
 * MODULE: Oxeylyzer's Counts Of A Text
 * DESCRIPTION:
 * textTables' Oxeylyzer counts against a plain counter written from
 * the documented rules: the text becomes a line of tokens (a kept character,
 * a Shift token, or a gap for a dropped character), and every pair 0 to 3
 * tokens apart and every triple is counted on that line.
 *
 * WHAT IS CHECKED:
 * 1. Which characters are kept, folded or dropped, one by one.
 * 2. When a capital writes its Shift token, held across dropped characters.
 * 3. The pairs, skipgrams and totals of short and of long mixed texts.
 * 4. A refusal of anything but a text.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { randomText } = require('../lib/analysis_scores_oracles.cjs');

const check = createChecks('analysers: oxeylyzer_text');
const { scores } = loadAnalysis();

// ===================================
// ======= 1/ The token line =========
// ===================================

const SHIFT = 'Shift';
const GAP = 'gap';
const LETTERS = 'abcdefghijklmnopqrstuvwxyz';
const UNSHIFTED = "[]/=-\\',.;`1234567890";
// Each Shift form above the key it is typed on, and the typographic quotes.
const SHIFT_FORMS = '{}?+_|"<>:~!@#$%^&*()“”«»';
const THEIR_KEYS = "[]/=-\\',.;`1234567890''''";
// Characters read as another one, without Shift.
const LOOKALIKES = { '´': "'", '‘': "'", '’': "'", ʹ: "'", '͵': "'", '÷': '/', '–': '-' };

/** What a character is for Oxeylyzer: {token, shifted}, or null when dropped. */
function read(char) {
	if (LETTERS.includes(char) || UNSHIFTED.includes(char)) return { token: char, shifted: false };
	if (LETTERS.toUpperCase().includes(char)) return { token: char.toLowerCase(), shifted: true };
	const form = SHIFT_FORMS.indexOf(char);
	if (form >= 0) return { token: THEIR_KEYS[form], shifted: true };
	return char in LOOKALIKES ? { token: LOOKALIKES[char], shifted: false } : null;
}

/** The line of tokens of a text, CR LF and CR read as one line feed. */
function tokenLine(text) {
	const line = [];
	let shiftHeld = false;
	for (const char of text.split('\r\n').join('\n').split('\r').join('\n')) {
		const key = read(char);
		if (key === null) {
			line.push(GAP);
			continue;
		}
		if (key.shifted && !shiftHeld) line.push(SHIFT);
		shiftHeld = key.shifted;
		line.push(key.token);
	}
	return line;
}

/** Every count of a text, in the shape textTables gives. */
function countText(text) {
	const line = tokenLine(text);
	/** The pairs `distance` tokens apart, and how many there are. */
	const pairs = (distance) => {
		const counts = {};
		let total = 0;
		for (let i = 0; i + distance < line.length; i++) {
			const ends = [line[i], line[i + distance]];
			if (ends.includes(GAP)) continue;
			total += 1;
			if (!ends.includes(SHIFT)) counts[ends.join('')] = (counts[ends.join('')] || 0) + 1;
		}
		return { counts, total };
	};
	const skips = [2, 3, 4].map(pairs);
	const triples = line.filter(
		(_, i) => i + 3 <= line.length && !line.slice(i, i + 3).includes(GAP)
	);
	return {
		chars: line.filter((token) => token !== GAP).length,
		bigrams: pairs(1).counts,
		skipgrams: skips.map((skip) => skip.counts),
		totals: {
			bigrams: pairs(1).total,
			skipgrams: skips.map((skip) => skip.total),
			trigrams: triples.length
		}
	};
}

const countsOf = (text) => scores.textTables(text).oxeylyzer;

// =================================
// ======= 2/ Each character =======
// =================================

check('each character is kept, folded with or without Shift, or dropped', () => {
	const printable = Array.from({ length: 0x7f - 0x20 }, (_, i) => String.fromCharCode(0x20 + i));
	const others = Array.from('“”«»´‘’ʹ͵÷–éÉßµ€…\u2014\u00a0\n\t😀');
	for (const char of printable.concat(others)) {
		// Between two letters: a pair on each side when it is kept, one more
		// token when it takes Shift, a skipgram only when it is dropped.
		const got = countsOf(`x${char}y`);
		const key = read(char);
		if (key === null) {
			assert.equal(got.chars, 2, char);
			assert.deepEqual(got.bigrams, {}, char);
			assert.deepEqual(got.skipgrams[0], { xy: 1 }, char);
		} else if (key.shifted) {
			assert.equal(got.chars, 4, char);
			assert.deepEqual(got.bigrams, { [`${key.token}y`]: 1 }, char);
			assert.deepEqual(got.skipgrams[0], { [`x${key.token}`]: 1 }, char);
		} else {
			assert.equal(got.chars, 3, char);
			const expected = {};
			for (const pair of [`x${key.token}`, `${key.token}y`])
				expected[pair] = (expected[pair] || 0) + 1;
			assert.deepEqual(got.bigrams, expected, char);
		}
	}
});

// ===============================
// ======= 3/ Whole texts ========
// ===============================

check('a capital writes Shift unless the last kept character was shifted', () => {
	// Shift a b: the first capital writes it, though nothing came before.
	assert.equal(countsOf('Ab').chars, 3);
	// Shift a b c: held through the capitals and across a dropped character.
	assert.equal(countsOf('AB C').chars, 4);
	assert.equal(countsOf('A\n\n  B').chars, 3);
	// Shift a b Shift c: released by the kept unshifted « b ».
	assert.equal(countsOf('Ab C').chars, 5);
});

check('CR LF, CR and LF are one dropped character each', () => {
	for (const end of ['\r\n', '\r', '\n']) {
		assert.deepEqual(countsOf(`a${end}b`).skipgrams, [{ ab: 1 }, {}, {}]);
		assert.deepEqual(countsOf(`a${end}${end}b`).skipgrams, [{}, { ab: 1 }, {}]);
	}
});

check('short and long texts give what the plain counter gives', () => {
	const long = randomText('abcdeABC;:"1! é\n\r’\u2014', 1500, 17);
	for (const text of ['', ' ', 'a', 'A', 'ab', 'aB', 'abcde', 'a b  c', 'The End.\r\nOK?', long])
		assert.deepEqual(countsOf(text), countText(text));
});

check('only a text can be counted', () => {
	for (const input of [undefined, null, 12, ['a'], { text: 'a' }])
		assert.throws(() => scores.textTables(input), {
			name: 'Error',
			message: 'analyser_scores: textTables needs a text'
		});
});
