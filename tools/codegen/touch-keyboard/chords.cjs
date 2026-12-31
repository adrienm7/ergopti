// tools/codegen/touch-keyboard/chords.cjs

/**
 * ==============================================================================
 * MODULE: Chords Of Eight Fingers
 * DESCRIPTION:
 * Gives each letter the fingers that write it on an open screen: one finger for the
 * most frequent ones, two or three pressed together for the others.
 *
 * FEATURES & RATIONALE:
 * 1. No study times such chords on glass, so their order is a rule, not a measure:
 *    fewer fingers first, then those of both hands, then neighbors of one hand, then
 *    the strongest fingers. It is written here so that it can be argued with.
 * 2. A chord of three fingers stays in one hand and in a row: a hand laid down.
 * ==============================================================================
 */

'use strict';

/** The fingers from the left little one to the right little one, as the board numbers its keys. */
const FINGERS = ['1', '2', '3', '4', '5', '6', '7', '8'];
const HAND = FINGERS.length / 2;
/** What a press of each finger costs beside the index, one finger more being 1: the ring and little ones are weaker. */
const WEAK = [0.6, 0.3, 0.1, 0, 0, 0.1, 0.3, 0.6];
/** Two fingers of one hand that are not neighbors pull on each other. */
const APART = 0.8;
const SAME_HAND = 0.2;

/** What a chord costs, or Infinity when no hand should make it. */
function cost(fingers) {
	// The fingers come from the left to the right.
	const same = fingers.at(-1) < HAND || fingers[0] >= HAND;
	const gaps = fingers.slice(1).map((finger, i) => finger - fingers[i] - 1);
	const spread = same && gaps.some((gap) => gap > 0);
	if (fingers.length > 2 && (!same || spread)) return Infinity;
	// Without the 1, the roundings would put some equal chords in another order.
	const more = fingers.length - 1;
	return (
		more +
		(same ? SAME_HAND : 0) +
		(spread ? APART : 0) +
		fingers.reduce((sum, finger) => sum + WEAK[finger], 0)
	);
}

/** Every chord of one to three fingers a hand can make, the easiest first. */
function chords() {
	const all = [];
	for (let bits = 1; bits < 1 << FINGERS.length; bits++) {
		const fingers = FINGERS.map((_, i) => i).filter((i) => bits & (1 << i));
		if (fingers.length > 3 || cost(fingers) === Infinity) continue;
		all.push({ fingers: fingers.map((i) => FINGERS[i]).join(''), cost: cost(fingers) });
	}
	return all.sort(
		(a, b) =>
			a.cost - b.cost || a.fingers.length - b.fingers.length || a.fingers.localeCompare(b.fingers)
	);
}

/**
 * The chord of each character.
 * @param {string[]} characters The most frequent first.
 * @returns {{text: string, fingers: string}[]} In the same order.
 */
function table(characters) {
	const all = chords();
	if (all.length < characters.length) throw new Error('more characters than chords');
	return characters.map((text, i) => ({ text, fingers: all[i].fingers }));
}

module.exports = { chords, table };
