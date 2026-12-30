// tools/codegen/touch-keyboard/slide-errors.cjs

/**
 * ==============================================================================
 * MODULE: Slides That Miss Their Side
 * DESCRIPTION:
 * How often a thumb that slides to one side of a key is read as going to another,
 * and what that costs. A side owns the angle up to the middle of the next side with
 * a letter: the fewer letters around a key, the wider each one.
 *
 * FEATURES & RATIONALE:
 * 1. The spread of the thumb is a published measure: Kin, Hartmann and Agrawala 2010
 *    (EECS-2010-118), one thumb on a phone, two slides for each choice. Every slide went
 *    the right way in 98.3 % (left thumb) and 99.5 % (right thumb) of the choices among four
 *    directions, 90.4 % and 93.5 % among eight.
 * 2. What a mistake costs is ours: a movement to notice it, one to erase, one to write again.
 * ==============================================================================
 */

'use strict';

const { DIRECTIONS } = require('./thumb-model.cjs');

const mean = (a, b) => (a + b) / 2;
/** The share of single slides that missed: two of them made one choice. */
const missed = (right) => 1 - Math.sqrt(right);
const AMONG_FOUR = missed(mean(0.983, 0.995));
const AMONG_EIGHT = missed(mean(0.904, 0.935));

/** The share of a normal law beyond this many times its spread, on one side (Abramowitz and Stegun 26.2.17). */
function beyond(z) {
	const t = 1 / (1 + 0.2316419 * z);
	const sum = [1.330274429, -1.821255978, 1.781477937, -0.356563782, 0.31938153].reduce(
		(all, factor) => (all + factor) * t,
		0
	);
	return (sum * Math.exp((-z * z) / 2)) / Math.sqrt(2 * Math.PI);
}

const EIGHTH = 360 / DIRECTIONS.length;
/** A side never owns more than this, even alone on its key: a slide the other way is no slide to it. */
const WIDEST = 90;

/**
 * The spread of the angle of a slide, in degrees. Among four directions the borders are 45° away, too far for the
 * angle: what misses there does so for another reason (SLIP), and what eight directions add is the angle.
 * Its last digits settle near ties between two boards: another way to find it can move letters.
 */
const SLIP = AMONG_FOUR;
const SPREAD = (() => {
	let [low, high] = [1, 45];
	while (high - low > 1e-6) {
		const middle = (low + high) / 2;
		if (2 * beyond(EIGHTH / 2 / middle) > AMONG_EIGHT - SLIP) high = middle;
		else low = middle;
	}
	return low;
})();

/** The chance that an angle falls outside a sector, aimed at its middle, in degrees. */
const outside = (width) => 2 * beyond(width / 2 / SPREAD);

/** Three movements of a thumb: to see the mistake, to erase it, to write again. */
const MOVEMENT = 230;
const REPAIR = 3 * MOVEMENT;

/**
 * The chance that a slide misses its side.
 * @param {number} sides The sides with a letter, one bit each, from the north clockwise.
 * @param {number} side The side meant, one of them.
 * @returns {number} From 0 to 1.
 */
function chance(sides, side) {
	const has = (one) => sides & (1 << (one + DIRECTIONS.length) % DIRECTIONS.length);
	if (!has(side)) throw new Error(`no letter to the side ${side} of the sides ${sides}`);
	const gap = (step) => {
		let away = 1;
		// The side itself ends the turn when it is alone.
		while (!has(side + step * away)) away++;
		return Math.min(WIDEST, (away * EIGHTH) / 2);
	};
	return SLIP + beyond(gap(1) / SPREAD) + beyond(gap(-1) / SPREAD);
}

/**
 * The mistakes of one key.
 * @param {number} tap How often its touch is wanted.
 * @param {number[]} slides How often each side is, whatever it says of a side without a letter; `used` tells which have one.
 * @param {number} used The sides with a letter, as bits.
 * @returns {number} The mistakes, in the unit of the frequencies.
 */
function mistakes(tap, slides, used) {
	return slides.reduce(
		(sum, often, side) => (used & (1 << side) ? sum + often * chance(used, side) : sum),
		// Beside a side with a letter, a touch that slips writes it.
		used ? tap * SLIP : 0
	);
}

module.exports = { REPAIR, chance, mistakes, outside };
