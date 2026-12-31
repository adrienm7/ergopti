// tools/codegen/touch-keyboard/braille-mixed.cjs

/**
 * ==============================================================================
 * MODULE: Mixed Cells Of Braille
 * DESCRIPTION:
 * Cells of a contracted braille put side by side in any order, as no hand would write
 * them: the two readers (braille-words.cjs and BrailleWords.java) must read the same.
 *
 * FEATURES & RATIONALE:
 * 1. The words of the manuals follow the rules: they never meet a sign after the wrong
 *    one, a digit in a word or a group with nothing beside it. A finger that slips does.
 * 2. Each kind of sign is as likely as the others, so that the rare ones meet too.
 * 3. The draw is the same at each build: a difference found once is found again.
 * ==============================================================================
 */

'use strict';

const COUNT = 6000;
const MOST_CELLS = 5;
/** Marks that are letters of the code and that contractions treat apart. */
const MARKS = "'-.,";
/** The likelihoods of the words, from « unknown » (0) up. */
const LIKELY = 4;
const SEED = 1;
/** The generator of the C standard: its low bits repeat, so they are dropped. */
const [FACTOR, STEP, LOW_BITS] = [1103515245, 12345, 8];

/** A draw below a number, the same from one run to the next. */
function draws(seed) {
	let state = seed;
	return (below) => {
		state = (Math.imul(state, FACTOR) + STEP) >>> 0;
		return (state >>> LOW_BITS) % below;
	};
}

/** How likely a word is said to be: anything, but computed the same by BrailleMixedTest.java. */
const weigh = (word) =>
	[...Array(word.length).keys()].reduce((sum, at) => sum + word.charCodeAt(at), 0) % LIKELY;

/**
 * Different rows of cells, each drawn from the signs of a code.
 * @param {object} base The code of the letters.
 * @param {object} more Its contractions.
 * @param {string[][]} cases The words of the manuals, their cells first.
 * @returns {string[]} The cells of each row, with a space between two.
 */
function mixed(base, more, cases) {
	const dots = (list) => list.map((one) => one.dots);
	const kinds = [
		...[base.letters, base.digits, base.pairs, more.words, more.opens, more.closes].map(dots),
		...[more.groups, more.endings, more.apostrophe.short].map(dots),
		[base.number, base.letter, base.capital, more.emphasis].filter(Boolean),
		dots(base.letters.filter(({ text }) => MARKS.includes(text))),
		cases.map(([cells]) => cells)
	].filter((list) => list.length);
	const draw = draws(SEED);
	const one = (list) => list[draw(list.length)];
	const rows = new Set();
	while (rows.size < COUNT)
		rows.add(Array.from({ length: 1 + draw(MOST_CELLS) }, () => one(one(kinds))).join(' '));
	return [...rows];
}

/** The dots of every cell. */
const CELLS = Array.from({ length: 63 }, (_, cell) =>
	[1, 2, 3, 4, 5, 6].filter((dot) => ((cell + 1) >> (dot - 1)) & 1).join('')
);

/** Every pair of cells, then every three of those that say how the others are read: a sign may stand anywhere. */
function swept(base, more) {
	const written = (texts) =>
		base.letters.filter(({ text }) => texts.includes(text)).map(({ dots }) => dots);
	const special = [
		...[base.capital, base.number, base.letter, more.emphasis].filter(Boolean),
		...written("'-,ab"),
		...['€', '['].flatMap((sign) => base.pairs.find(({ text }) => text === sign).dots.split(' ')),
		...more.closes.map(({ dots }) => dots).filter((dots) => !dots.includes(' '))
	];
	const cells = [...new Set(special)];
	return [
		...CELLS.flatMap((one) => CELLS.map((two) => `${one} ${two}`)),
		...cells.flatMap((one) =>
			cells.flatMap((two) => cells.map((three) => `${one} ${two} ${three}`))
		)
	];
}

module.exports = Object.freeze({ mixed, swept, weigh });
