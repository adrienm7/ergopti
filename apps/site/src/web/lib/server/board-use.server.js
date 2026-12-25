// apps/site/src/web/lib/server/board-use.server.js

/**
 * ==============================================================================
 * MODULE: Board Use
 * DESCRIPTION:
 * The drawings that show the layout at work rather than its characters: the
 * keys coloured by how often they are pressed, and the rolls, pairs and triples
 * of letters that neighbouring fingers of one hand type in one movement.
 *
 * FEATURES & RATIONALE:
 * 1. The counts are those of the corpus the rankings use, so the drawings and
 *    the figures tell the same story.
 * 2. Colour is never the only cue: the caption names the busiest keys, and the
 *    keys of a roll are numbered in the order they are pressed.
 * ==============================================================================
 */

import { getGeometry } from '@ergopti/keyviz';
import { SITE_GEOMETRY } from '../keyboard/siteGeometry.js';
import { keyTexts, markedBoard } from './data.server.js';
import { readJson, repoPaths } from './driver-files.server.js';

/** The text counted: French Wikipedia. */
const CORPUS = ['french', 'frequency', 'leipzig', 'fr_wikipedia_2021_1M.json'];
/** How much of the accent the strongest key takes: more, and its letter would lose its contrast. */
const DEEPEST_TINT = 40;
const FREQUENCY = 'frequency';
/** How many rolls of each length the list offers. */
const ROLLS = { trigrams: 3, bigrams: 6 };
/** The signs each layer types, and whether their no-break space comes with them. */
const PUNCTUATION = {
	shift: { signs: ';:?!', spaced: true },
	option: { signs: ';:?!', spaced: false }
};
/** The fingers that roll, from the outside of the hand to the inside. */
const FINGERS = ['pinky', 'ring', 'middle', 'index'];

/** A key's colours: a share of the accent on its face. */
const tinted = (tint) => ({
	'--face': `color-mix(in oklab, var(--accent) ${tint}%, var(--raised))`,
	'--glow': 'var(--edge)'
});

/** The counts of the corpus without those that hold a space, and their sum. */
function counts(kind) {
	const entries = Object.entries(
		readJson(repoPaths.abs('corpus.languages', ...CORPUS))[kind]
	).filter(([text]) => !/\s/.test(text));
	return { entries, total: entries.reduce((sum, [, count]) => sum + count, 0) };
}

/** How often each key is pressed, its Shift output counted with it, as shares of all characters. */
function keyShares() {
	const { entries, total } = counts('chars');
	const counted = new Map(entries);
	return Object.entries(keyTexts()).map(([code, { base, shift }]) => {
		const typed = [...new Set([base, shift])];
		return { code, share: typed.reduce((sum, text) => sum + (counted.get(text) ?? 0), 0) / total };
	});
}

/** The keys coloured by use. */
function frequencyBoard() {
	const shares = keyShares();
	const most = Math.max(...shares.map(({ share }) => share));
	return markedBoard(
		FREQUENCY,
		Object.fromEntries(
			shares.map(({ code, share }) => [
				code,
				{ style: tinted(Math.round((share / most) * DEEPEST_TINT)) }
			])
		)
	);
}

/** The words of that drawing. */
function frequencyWords({ t, number }) {
	const texts = keyTexts();
	const [first, second, third] = keyShares()
		.sort((a, b) => b.share - a.share)
		.map(({ code, share }) => `${texts[code].shift}\u00a0(${number(share, { style: 'percent' })})`);
	return {
		id: FREQUENCY,
		name: t(`board.layers.${FREQUENCY}.name`),
		caption: t(`board.layers.${FREQUENCY}.caption`, { first, second, third })
	};
}

/** Whether neighbouring fingers of one hand type a text on one row, in one direction. */
function isRoll(keys) {
	if (keys.some((key) => key === undefined)) return false;
	const [first, second] = keys;
	const step = second.finger - first.finger;
	return (
		Math.abs(step) === 1 &&
		keys.every(
			({ hand, row, finger }, i) =>
				hand === first.hand && row === first.row && finger === first.finger + i * step
		)
	);
}

/** The most frequent rolls: three keys, then two. */
function rolls() {
	const texts = keyTexts();
	const keys = new Map(
		getGeometry(SITE_GEOMETRY)
			.keys.filter(({ code, finger }) => texts[code] && FINGERS.includes(finger))
			.map(({ code, hand, finger, y }) => [
				texts[code].base,
				{ code, hand, finger: FINGERS.indexOf(finger), row: y }
			])
	);
	return Object.entries(ROLLS).flatMap(([kind, count]) => {
		const { entries, total } = counts(kind);
		return entries
			.filter(([text]) => isRoll([...text].map((character) => keys.get(character))))
			.sort(([, a], [, b]) => b - a)
			.slice(0, count)
			.map(([text, times]) => ({
				id: `roll-${text}`,
				letters: [...text.toUpperCase()],
				codes: [...text].map((character) => keys.get(character).code),
				share: times / total
			}));
	});
}

/** A few keys brought forward on one layer, each with its own mark. */
function pointedBoard(id, marked, layer) {
	const marks = Object.fromEntries(
		Object.keys(keyTexts()).map((code) => [code, { style: tinted(0) }])
	);
	for (const [code, mark] of marked) marks[code] = { style: tinted(DEEPEST_TINT), ...mark };
	return markedBoard(id, marks, layer);
}

/**
 * Keys numbered in the order they are pressed.
 * @param {{id: string, codes: string[]}} pressed The drawing's own name and the keys.
 * @param {string} [layer] The layer drawn, the keys alone without it.
 * @returns {string} SVG.
 */
export const rollBoard = ({ id, codes }, layer) =>
	pointedBoard(
		id,
		codes.map((code, i) => [code, { badge: String(i + 1) }]),
		layer
	);

/**
 * The two ways to type the signs French sets a space before: with Shift the space comes along,
 * with AltGr the sign comes alone.
 * @returns {{id: string, svg: string}[]} The Shift layer, then the AltGr one.
 * @throws {Error} When a layer no longer types its signs so: the page must stop saying it.
 */
export function punctuationBoards() {
	const texts = Object.entries(keyTexts());
	return Object.entries(PUNCTUATION).map(([layer, { signs, spaced }]) => {
		const marked = [...signs].map((sign) => {
			const typed = spaced ? new RegExp(`^[\\u00a0\\u202f]\\${sign}$`) : new RegExp(`^\\${sign}$`);
			const key = texts.find(([, text]) => typed.test(text[layer]));
			if (!key)
				throw new Error(`board: the ${layer} layer no longer types ${sign} as the page says`);
			return [key[0], {}];
		});
		return { id: layer, svg: pointedBoard(`punctuation-${layer}`, marked, layer) };
	});
}

/** The words of one roll. */
function rollWords({ id, letters, share }, { t, number }) {
	return {
		id,
		name: letters.join(' '),
		caption: t(`board.roll_caption.${letters.length === 2 ? 'pair' : 'triple'}`, {
			letters: letters.join(', '),
			share: number(share, { style: 'percent', maximumFractionDigits: 1 })
		})
	};
}

/**
 * The drawings of the layout at work, for the list under the keyboard.
 * @param {ReturnType<import('#lib/i18n/index.js').translator>} words The page's translator.
 * @returns {{id: string, layers: {id: string, name: string, caption: string}[]}[]} Two groups.
 */
export function useGroups(words) {
	return [
		{ id: 'use', layers: [frequencyWords(words)] },
		{ id: 'rolls', layers: rolls().map((roll) => rollWords(roll, words)) }
	];
}

/**
 * Every drawing of the layout at work.
 * @returns {Map<string, () => string>} What draws each one, by its id.
 */
export function useBoards() {
	return new Map([
		[FREQUENCY, frequencyBoard],
		...rolls().map((roll) => [roll.id, () => rollBoard(roll)])
	]);
}
