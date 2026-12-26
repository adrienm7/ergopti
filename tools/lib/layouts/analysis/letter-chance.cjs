// tools/lib/layouts/analysis/letter-chance.cjs

/**
 * ==============================================================================
 * MODULE: Letter Chance
 * DESCRIPTION:
 * Sets a layout's letters beside the same letters thrown at random on the same
 * keys: does it keep the letters that follow each other apart, and does it
 * spare the fingers, more than chance would?
 *
 * FEATURES & RATIONALE:
 * 1. Letters only, accents aside, on the keys where the layout has them: nothing
 *    but the order of the letters differs between the layout and the draws.
 * 2. The draws come from a fixed seed, so a build gives the same figures twice.
 * ==============================================================================
 */

'use strict';

const LETTERS = Object.freeze([...'abcdefghijklmnopqrstuvwxyz']);
const PERCENT = 100;
/** Enough draws for a rank in whole percent to hold from one seed to another. */
const DRAWS = 4000;
const SEED = 1;

/** A repeatable source of numbers between 0 and 1 (mulberry32). */
function numbers(seed) {
	let state = seed;
	return () => {
		state = (state + 0x6d2b79f5) | 0;
		let mixed = Math.imul(state ^ (state >>> 15), 1 | state);
		mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed;
		return ((mixed ^ (mixed >>> 14)) >>> 0) / 2 ** 32;
	};
}

/** The pairs of two different letters of a text, with their share, by letter index. */
function pairsOf(bigrams) {
	const counts = new Map();
	let total = 0;
	for (const [pair, count] of Object.entries(bigrams)) {
		const letters = [...pair.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '')];
		const [first, second] = letters.map((letter) => LETTERS.indexOf(letter));
		if (letters.length !== 2 || first < 0 || second < 0 || first === second) continue;
		const key = first * LETTERS.length + second;
		counts.set(key, (counts.get(key) ?? 0) + count);
		total += count;
	}
	if (total === 0) throw new Error('letter chance: no pair of letters to count');
	return [...counts].map(([key, count]) => ({
		first: Math.floor(key / LETTERS.length),
		second: key % LETTERS.length,
		share: count / total
	}));
}

/**
 * A layout's letters against chance.
 * @param {{x: number, y: number, finger: string}[]} keys The key of each letter, a to z.
 * @param {Record<string, number>} bigrams How often each pair of characters appears.
 * @returns {{distance: number, distance_random: number, same_finger: number,
 *   same_finger_random: number, same_finger_beaten: number}} The mean distance between two
 *   letters in a row, in key widths; the share of pairs one finger types; the same on
 *   average at random; and the share of the draws that load one finger more.
 */
function againstChance(keys, bigrams) {
	if (keys.length !== LETTERS.length) throw new Error('letter chance: a key per letter');
	const pairs = pairsOf(bigrams);
	const measure = (places) => {
		let distance = 0;
		let sameFinger = 0;
		for (const { first, second, share } of pairs) {
			const [a, b] = [places[first], places[second]];
			distance += share * Math.hypot(a.x - b.x, a.y - b.y);
			if (a.finger === b.finger) sameFinger += share * PERCENT;
		}
		return { distance, sameFinger };
	};
	const own = measure(keys);
	const random = numbers(SEED);
	const places = [...keys];
	const drawn = Array.from({ length: DRAWS }, () => {
		for (let i = places.length - 1; i > 0; i--) {
			const j = Math.floor(random() * (i + 1));
			[places[i], places[j]] = [places[j], places[i]];
		}
		return measure(places);
	});
	const mean = (name) => drawn.reduce((sum, draw) => sum + draw[name], 0) / DRAWS;
	return {
		distance: own.distance,
		distance_random: mean('distance'),
		same_finger: own.sameFinger,
		same_finger_random: mean('sameFinger'),
		same_finger_beaten:
			(drawn.filter(({ sameFinger }) => sameFinger > own.sameFinger).length / DRAWS) * PERCENT
	};
}

module.exports = Object.freeze({ LETTERS, againstChance });
