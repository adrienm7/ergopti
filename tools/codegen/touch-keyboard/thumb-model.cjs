// tools/codegen/touch-keyboard/thumb-model.cjs

/**
 * ==============================================================================
 * MODULE: Thumb Movement Model
 * DESCRIPTION:
 * How long a thumb takes to write a text on a board of the phone keyboard. The
 * figures are published measures, never guesses; what they are used for is in
 * packages/features/touch-keyboard/docs/boards.md.
 *
 * FEATURES & RATIONALE:
 * 1. A slide is one more movement of the thumb, so taps and slides are compared
 *    in the same unit: milliseconds.
 * 2. The time is that of an expert who never hesitates. It ranks arrangements; it
 *    promises no speed to anybody.
 * ==============================================================================
 */

'use strict';

/** The size of a density-independent pixel, in millimeters: 160 of them make an inch. */
const MM_PER_DP = 25.4 / 160;

/**
 * Trudeau et al. 2012 (Human Factors 54, 52), thumb of the hand that holds the phone:
 * 19.6 mm in 271 ms and 40.0 mm in 337 ms, for touches spread over 3.6 and 3.8 mm.
 * Fitts' law, MT = a + b log2(A / W + 1), goes through both.
 */
const NEAR = { distance: 19.6, width: 3.6, time: 271 };
const FAR = { distance: 40, width: 3.8, time: 337 };
const bits = (distance, width) => Math.log2(distance / width + 1);
const SLOPE =
	(FAR.time - NEAR.time) / (bits(FAR.distance, FAR.width) - bits(NEAR.distance, NEAR.width));
const INTERCEPT = NEAR.time - SLOPE * bits(NEAR.distance, NEAR.width);

/** MacKenzie and Soukoreff 2002 (Graphics Interface): the same key again, and the least between two thumbs. */
const REPEAT = 176;
const ALTERNATE = REPEAT / 2;

/**
 * The same study: bits per second of a right thumb by orientation, and by how much « outward » beats
 * « inward » there. The order is that of the compass, clockwise from the north.
 */
const RATES = { ns: [14.6, 0.05], nesw: [15.6, 0.05], ew: [13.8, 0.13], nwse: [14, 0.13] };
const MEAN_RATE = Object.values(RATES).reduce((sum, [rate]) => sum + rate, 0) / 4;
const DIRECTIONS = ['n', 'ne', 'e', 'se', 's', 'sw', 'w', 'nw'];
const OUTWARD = new Set(['n', 'nw', 'w', 'sw']);
const orientation = (direction) =>
	Object.keys(RATES).find((name) =>
		direction.length === 1
			? name.length === 2 && name.includes(direction)
			: name.length === 4 && name.includes(direction)
	);

/** How much longer than usual a movement to this side takes a right thumb. */
const EFFORT = DIRECTIONS.map((direction) => {
	const [rate, gain] = RATES[orientation(direction)];
	return MEAN_RATE / (rate * (1 + (OUTWARD.has(direction) ? gain : -gain) / 2));
});

/**
 * Trudeau et al. 2012 (Journal of Biomechanics 45, 2349), table 1: bits per second by place, for the two lower
 * rows of keys of the phone, where a keyboard stands; left to right under a right thumb.
 */
const PLACES = [
	[12.6, 12.1, 11.5],
	[11.7, 11.9, 11.3]
];
const MEAN_PLACE = PLACES.flat().reduce((sum, rate) => sum + rate, 0) / PLACES.flat().length;

const between = (a, b, share) => a + (b - a) * share;
const clamp = (value) => Math.min(1, Math.max(0, value));

/** How much longer than usual a movement that ends here takes; x and y go from 0 to 1 across the keys. */
function reach(x, y) {
	const at = clamp(x) * 2;
	const left = Math.min(1, Math.floor(at));
	const row = (rates) => between(rates[left], rates[left + 1], at - left);
	return MEAN_PLACE / between(row(PLACES[0]), row(PLACES[1]), clamp(y));
}

/** How far a slide goes, in mm: what the keyboard asks for, and a little more. */
const SLIDE = 7;
/** Eight directions share the circle: the slide may end anywhere in its own share. */
const SLIDE_WIDTH = 2 * SLIDE * Math.tan(Math.PI / DIRECTIONS.length);

/** The time a slide adds to the touch it starts with. */
const slideTime = (direction, mirrored) =>
	INTERCEPT + SLOPE * bits(SLIDE, SLIDE_WIDTH) * EFFORT[mirrored ? mirror(direction) : direction];

/** The direction seen in a mirror. */
const mirror = (direction) => (DIRECTIONS.length - direction) % DIRECTIONS.length;

/** The unit vector of a direction, y going down. */
const vector = (direction) => {
	const angle = (direction * 2 * Math.PI) / DIRECTIONS.length;
	return [Math.sin(angle), -Math.cos(angle)];
};

/** The nearest of the eight directions of a movement. */
const headed = (dx, dy) =>
	Math.round((Math.atan2(dx, -dy) * DIRECTIONS.length) / (2 * Math.PI) + DIRECTIONS.length) %
	DIRECTIONS.length;

/**
 * A place to write from: a key, touched or slid from.
 * @typedef {object} Slot
 * @property {number} x The middle of the key, in mm.
 * @property {number} y The same, down.
 * @property {number} width The smaller side of the key, in mm.
 * @property {number|null} direction The direction of the slide, or null for a touch.
 * @property {boolean} left Whether the left thumb types it.
 * @property {number} reach What the place costs (reach).
 * @property {number} [extra] Milliseconds no movement explains: a key held.
 */

/** The time one thumb takes from the end of a slot to the end of the next one. */
function same(from, to) {
	const [ex, ey] = from.direction === null ? [0, 0] : vector(from.direction);
	const dx = to.x - from.x - ex * SLIDE;
	const dy = to.y - from.y - ey * SLIDE;
	const distance = Math.hypot(dx, dy);
	const way = headed(dx, dy);
	const effort = EFFORT[to.left ? mirror(way) : way] * to.reach;
	const travel = INTERCEPT + SLOPE * bits(distance, to.width) * effort;
	return (
		Math.max(REPEAT, travel) +
		(to.direction === null ? 0 : slideTime(to.direction, to.left)) +
		(to.extra ?? 0)
	);
}

/** The time of the last of three slots, once two thumbs may share them: MacKenzie and Soukoreff 2002, equation 11. */
function shared(before, from, to) {
	if (from.left === to.left) return same(from, to);
	const own = (to.direction === null ? 0 : slideTime(to.direction, to.left)) + (to.extra ?? 0);
	const ready =
		before && before.left === to.left ? same(before, to) - shared(null, before, from) : 0;
	return Math.max(ALTERNATE, ready, own);
}

module.exports = {
	ALTERNATE,
	DIRECTIONS,
	EFFORT,
	INTERCEPT,
	MM_PER_DP,
	REPEAT,
	SLIDE,
	SLOPE,
	headed,
	mirror,
	reach,
	same,
	shared,
	slideTime,
	vector
};
