// tools/lib/layouts/analysis/letter-places.cjs

/**
 * ==============================================================================
 * MODULE: Letter Places
 * DESCRIPTION:
 * Where the designers of many layouts put each letter: on the row the fingers
 * rest on or not, and under which finger.
 *
 * FEATURES & RATIONALE:
 * 1. Two layouts with the same 26 letters on the same keys count once: a layout
 *    published for several boards would weigh more than the others.
 * 2. A layout that types a letter otherwise than alone on a key is left out, so
 *    every letter is counted on the same layouts.
 * ==============================================================================
 */

'use strict';

const LETTERS = Object.freeze([...'abcdefghijklmnopqrstuvwxyz']);
/** The keys the eight fingers rest on. */
const RESTING = new Set(['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon']);
const PERCENT = 100;

/** The key of each letter of a layout, or null when one has none of its own. */
function placesOf({ rows }) {
	const places = new Map();
	for (const [code, [base]] of Object.entries(rows))
		if (LETTERS.includes(base) && !places.has(base)) places.set(base, code);
	return places.size === LETTERS.length ? LETTERS.map((letter) => places.get(letter)) : null;
}

/**
 * The layouts that give each letter a key, those with the same letters on the same keys once.
 * @param {{rows: Record<string, unknown[]>}[]} layouts The layouts.
 * @returns {{layout: object, places: string[]}[]} Each one with the key of each letter, a to z.
 */
function distinctLayouts(layouts) {
	const seen = new Map();
	for (const layout of layouts) {
		const places = placesOf(layout);
		if (places && !seen.has(places.join())) seen.set(places.join(), { layout, places });
	}
	return [...seen.values()];
}

/**
 * Where the letters sit in a set of layouts.
 * @param {{rows: Record<string, unknown[]>}[]} layouts The layouts.
 * @param {(layout: object, code: string) => string} fingerOf The finger of a key: « middle ».
 * @returns {{count: number, letters: Record<string, {resting: number, finger: string,
 *   finger_share: number}>}} How many layouts count, and for each letter the share of them
 *   that put it under a resting finger, its most common finger and the share that gives it.
 */
function letterPlaces(layouts, fingerOf) {
	const distinct = distinctLayouts(layouts);
	const count = distinct.length;
	if (count === 0) throw new Error('letter places: no layout has a key for each letter');
	const share = (part) => (part / count) * PERCENT;
	const letters = {};
	LETTERS.forEach((letter, i) => {
		const fingers = {};
		let resting = 0;
		for (const { layout, places } of distinct) {
			const finger = fingerOf(layout, places[i]);
			fingers[finger] = (fingers[finger] ?? 0) + 1;
			if (RESTING.has(places[i])) resting++;
		}
		const [[finger, times]] = Object.entries(fingers).sort((a, b) => b[1] - a[1]);
		letters[letter] = { resting: share(resting), finger, finger_share: share(times) };
	});
	return { count, letters };
}

module.exports = Object.freeze({ distinctLayouts, letterPlaces });
