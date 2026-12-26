// tools/lib/layouts/analysis/key-use.cjs

/**
 * ==============================================================================
 * MODULE: Key Use
 * DESCRIPTION:
 * How often each physical key of a usual layout (the layout editor's reference
 * AZERTY and QWERTY) is pressed to type a text, from the text's character
 * counts. The Learn articles quote and draw these shares.
 *
 * FEATURES & RATIONALE:
 * 1. A press is a key going down: a capital presses Shift and its letter, an
 *    accent made with a dead key presses both keys.
 * 2. Each character takes the first layer that types it, the plainest press.
 * 3. A character the layout cannot type is counted apart, never dropped in
 *    silence: its share is part of the result.
 * ==============================================================================
 */

'use strict';

/** The modifiers each cell of a reference row needs: base, Shift, AltGr, both. */
const CELL_MODIFIERS = Object.freeze([[], ['Shift'], ['AltGr'], ['Shift', 'AltGr']]);

/** Characters a typist presses as another one: software curls the quote or widens the space. */
const TYPED_AS = Object.freeze({ '\u2019': "'", '\u00a0': ' ', '\u202f': ' ' });

/** How many keys the « most used » share adds up. */
const TOP_KEYS = 10;

/**
 * The keys that type each character of a layout.
 * @param {{rows: Record<string, Array<string|{dead: string}|null>>,
 *   dead: Record<string, {compose: Record<string, string>}>}} layout A reference layout.
 * @returns {Map<string, string[]>} The keys pressed, modifiers first, by character.
 */
function keysByCharacter(layout) {
	const typed = new Map();
	const dead = [];
	const add = (character, keys) => {
		if (!typed.has(character)) typed.set(character, keys);
	};
	CELL_MODIFIERS.forEach((modifiers, cell) => {
		for (const [code, row] of Object.entries(layout.rows)) {
			const value = row[cell];
			if (typeof value === 'string') add(value, [...modifiers, code]);
			else if (value) dead.push({ name: value.dead, keys: [...modifiers, code] });
		}
	});
	const plain = new Map(typed);
	for (const { name, keys } of dead)
		for (const [letter, composed] of Object.entries(layout.dead[name].compose))
			if (plain.has(letter)) add(composed, [...keys, ...plain.get(letter)]);
	return typed;
}

/**
 * The share of the presses each key takes.
 * @param {object} layout A reference layout, as keysByCharacter takes it.
 * @param {Record<string, number>} characters How often each character occurs.
 * @returns {{shares: Record<string, number>, top: number, missing: number}} In percent: each
 *   key's share of the presses, the share of the most used ones together, and the
 *   share of the characters the layout cannot type.
 * @throws {Error} When the layout types none of the characters.
 */
function keyUse(layout, characters) {
	const typed = keysByCharacter(layout);
	const presses = {};
	let pressed = 0;
	let counted = 0;
	let missing = 0;
	for (const [character, count] of Object.entries(characters)) {
		counted += count;
		const keys = typed.get(TYPED_AS[character] ?? character);
		if (!keys) missing += count;
		for (const key of keys ?? []) {
			presses[key] = (presses[key] ?? 0) + count;
			pressed += count;
		}
	}
	if (pressed === 0) throw new Error('key use: the layout types none of the characters');
	const percent = (count) => (count / pressed) * 100;
	const ranked = Object.values(presses).sort((a, b) => b - a);
	return {
		shares: Object.fromEntries(
			Object.entries(presses).map(([key, count]) => [key, percent(count)])
		),
		top: percent(ranked.slice(0, TOP_KEYS).reduce((sum, count) => sum + count, 0)),
		missing: (missing / counted) * 100
	};
}

module.exports = Object.freeze({ TOP_KEYS, keyUse, keysByCharacter });
