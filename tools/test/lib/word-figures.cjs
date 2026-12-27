// tools/test/lib/word-figures.cjs

/**
 * ==============================================================================
 * MODULE: Figures Of The Words In Context
 * DESCRIPTION:
 * Reads what the Java measures of the word engine print (Measure, MeasureMistakes,
 * MeasureSigns), for test-word-context.cjs to hold them to their record.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');

/** The least words of a kind of mistake for its figures to be held. */
const ENOUGH = 100;

/** The texts MeasureSigns must leave alone: right ones, without the space after a sign, and codes, prices and smileys. */
const SIGNED_TEXTS = 3;

/**
 * Reads the figures Measure prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, number>} The figures of the normal strength.
 */
function figures(text) {
	const line = (start) => text.split('\n').find((l) => l.startsWith(start)) ?? '';
	const number = (start, label) => {
		const found = new RegExp(`${label} ([\\d.]+)`).exec(line(start));
		assert.ok(found, `Measure prints no « ${label} » for ${start}`);
		return Number(found[1]);
	};
	return {
		next_first: number('suggest NORMAL', 'first'),
		next_in_three: number('suggest NORMAL', 'in three'),
		keys_saved_one: number('suggest NORMAL', 'keys saved, one'),
		keys_saved_three: number('suggest NORMAL', 'one [\\d.]+ %, three'),
		repaired: number('correct NORMAL', 'repaired'),
		made_another_word: number('correct NORMAL', 'made another word'),
		next_letter_first: number('next letter', 'likeliest'),
		wrong_letters_noisy: number('noise 0.24, areas 1.0', 'after correction'),
		right_words_changed: number('correct NORMAL', 'right words changed')
	};
}

/**
 * Reads the figures MeasureMistakes prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, Record<string, number>>} By kind of mistake; « right » is in words out of a thousand.
 */
function mistakeFigures(text) {
	const found = {};
	const kinds =
		/^(\w+): (\d+) words, repaired ([\d.]+) %, wrong ([\d.]+) %; (\d+) with the next word, repaired ([\d.]+) %, wrong ([\d.]+) %; with two, repaired ([\d.]+) %, wrong ([\d.]+) %$/gm;
	for (const [, kind, all, repaired, wrong, followed, ...later] of text.matchAll(kinds)) {
		// A language without accents or apostrophes has too few of them to tell anything.
		if (Number(all) >= ENOUGH) {
			found[kind] = { repaired: Number(repaired), wrong: Number(wrong) };
		}
		if (Number(followed) >= ENOUGH) {
			const [repairedNext, wrongNext, repairedBeyond, wrongBeyond] = later.map(Number);
			found[kind].repaired_next = repairedNext;
			found[kind].wrong_next = wrongNext;
			found[kind].repaired_beyond = repairedBeyond;
			found[kind].wrong_beyond = wrongBeyond;
		}
	}
	const right =
		/^right words: \d+, changed ([\d.]+) in 1000; .* changed ([\d.]+) in 1000; .* changed ([\d.]+) in 1000$/m.exec(
			text
		);
	assert.ok(right, `MeasureMistakes prints no right words: ${text.slice(-400)}`);
	const [wrong, wrongNext, wrongBeyond] = right.slice(1).map(Number);
	found.right = { wrong, wrong_next: wrongNext, wrong_beyond: wrongBeyond };
	return found;
}

/**
 * Reads the figures MeasureSigns prints for one language.
 * @param {string} text Its output.
 * @returns {Record<string, Record<string, number>>} By keyboard: the letters given back in the place of a sign, in
 *     percent, and how many pieces of right text were changed.
 */
function signFigures(text) {
	const found = {};
	const back =
		/^(\w+): \d+ signs in the place of a letter, .*; with the next word, repaired ([\d.]+) %, wrong ([\d.]+) %$/gm;
	for (const [, keyboard, repaired, wrong] of text.matchAll(back)) {
		const changed = [...text.matchAll(new RegExp(`^${keyboard}: \\d+ .*, changed (\\d+)$`, 'gm'))];
		assert.equal(changed.length, SIGNED_TEXTS, `MeasureSigns: ${text.slice(-400)}`);
		const commas = new RegExp(
			`^${keyboard}: \\d+ commas typed as a letter, repaired ([\\d.]+) %; \\d+ letters brushed after a word, (\\d+) made a comma$`,
			'm'
		).exec(text);
		assert.ok(commas, `MeasureSigns prints no commas for ${keyboard}`);
		found[keyboard] = {
			repaired_commas: Number(commas[1]),
			wrong_commas: Number(commas[2]),
			repaired: Number(repaired),
			wrong: Number(wrong),
			changed: changed.reduce((sum, [, count]) => sum + Number(count), 0)
		};
	}
	return found;
}

module.exports = { figures, mistakeFigures, signFigures };
