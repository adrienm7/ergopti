// tools/codegen/touch-keyboard/arrange.cjs

/**
 * ==============================================================================
 * MODULE: Arrangement Search
 * DESCRIPTION:
 * Finds where to put each character of a board so that the model of the thumb
 * (thumb-model.cjs) writes the texts the fastest.
 *
 * FEATURES & RATIONALE:
 * 1. Simulated annealing over swaps, several times from other starts, drawn from a
 *    fixed seed: the same data give the same board.
 * 2. A swap only counts again the threes of characters it touches.
 * 3. A slide that misses its side costs what repairing it takes (slide-errors.cjs), so
 *    that a frequent letter does not stand among many others for a few milliseconds.
 * 4. The keys of the most frequent letters have no slide at all, and no key has many:
 *    a rule of its own, since people fear the mistakes more than they make them.
 * ==============================================================================
 */

'use strict';

const { seeded } = require('../../lib/seeded-random.cjs');
const { mistakes, REPAIR } = require('./slide-errors.cjs');
const { DIRECTIONS, shared } = require('./thumb-model.cjs');

const SPACE = ' ';
const RESTARTS = 6;
const STEPS = 60000;
/** The temperatures, in ms for one character: the first takes nearly any swap, the last only gains. */
const HOT = 3;
const COLD = 0.002;
/** The search reads the most frequent threes: 96 to 98 % of what is written; the figure given counts them all. */
const READ = 3000;
/** The touches this frequent, as a share of what is written, have no slide around them. */
const FREQUENT = 0.035;
/** No key has more slides than this. */
const MOST = 3;
/** What each slide too many costs, in ms for one character: more than any arrangement could save. */
const TOO_MANY = 20;

/**
 * A board to fill.
 * @typedef {object} Problem
 * @property {import('./thumb-model.cjs').Slot[]} slots Where a character may go; `key` tells its key.
 * @property {import('./thumb-model.cjs').Slot[]} spaces The space of the left thumb, then of the right; or one alone.
 * @property {[string, number][]} trigrams What is written, with its share.
 * @property {string[]} characters What must have a place.
 * @property {number} [most] The most slides of a key, when it is not MOST.
 */

/** The space the free thumb presses after a letter: MacKenzie and Soukoreff 2002. */
const spaceAfter = (spaces, slot) =>
	spaces.length === 1 ? spaces[0] : spaces.find(({ left }) => left !== (slot?.left ?? true));

/** The time of the third character of a three. */
function timeOf(text, placeOf, spaces) {
	const slots = [];
	for (const character of text)
		slots.push(character === SPACE ? spaceAfter(spaces, slots.at(-1)) : placeOf(character));
	return shared(slots[0], slots[1], slots[2]);
}

/**
 * The mean time of one character.
 * @param {[string, number][]} trigrams What is written.
 * @param {(character: string) => object} placeOf The slot of a character.
 * @param {object[]} spaces The slots of the space bar.
 * @returns {number} Milliseconds.
 */
function score(trigrams, placeOf, spaces) {
	let sum = 0;
	let weight = 0;
	for (const [text, share] of trigrams) {
		sum += share * timeOf(text, placeOf, spaces);
		weight += share;
	}
	return sum / weight;
}

/** How often a character is written, as the last one of the threes. */
function frequencyOf(trigrams, character) {
	let sum = 0;
	for (const [text, share] of trigrams) if (text[2] === character) sum += share;
	return sum;
}

/** The words a minute of a time for one character: a word counts five of them. */
const speed = (milliseconds) => 60000 / 5 / milliseconds;

/** One descent from a start of its own. */
function descend({ slots, spaces, trigrams, characters, most = MOST }, random) {
	const all = [...slots, ...spaces];
	const free = slots.length;
	const many = all.length;
	// The time of each three slots, once for all of them: a swap then only reads.
	const times = new Float32Array(many ** 3);
	for (let a = 0; a < many; a++)
		for (let b = 0; b < many; b++)
			for (let c = 0; c < many; c++)
				times[(a * many + b) * many + c] = shared(all[a], all[b], all[c]);
	const spaceFor = (slot) => (spaces.length === 1 ? free : all[slot].left ? free + 1 : free);
	const count = characters.length;
	const indexOf = new Map(characters.map((character, i) => [character, i]));
	const threes = trigrams
		.slice(0, READ)
		.map(([text, share]) => [...[...text].map((c) => (c === SPACE ? -1 : indexOf.get(c))), share]);
	const touching = characters.map(() => []);
	threes.forEach((three, i) => {
		for (const c of new Set(three.slice(0, 3))) if (c >= 0) touching[c].push(i);
	});
	// Characters first, then nothing: every slot holds one of them.
	const at = Int32Array.from({ length: free }, (_, i) => i);
	const held = Int32Array.from({ length: free }, (_, i) => i);
	for (let i = free - 1; i > 0; i--) {
		const j = Math.floor(random() * (i + 1));
		[at[i], at[j]] = [at[j], at[i]];
	}
	for (let i = 0; i < free; i++) held[at[i]] = i;
	const cost = ([a, b, c, share]) => {
		const first = a < 0 ? spaceFor(0) : at[a];
		const second = b < 0 ? spaceFor(first) : at[b];
		const third = c < 0 ? spaceFor(second) : at[c];
		return share * times[(first * many + second) * many + third];
	};
	const often = characters.map((character) => frequencyOf(trigrams, character));
	const keyed = Map.groupBy(
		slots.map((_, i) => i),
		(i) => slots[i].key
	);
	const slides = new Array(DIRECTIONS.length);
	/** What the slides of a key cost: the mistakes they bring, and being too many. */
	const crowd = (key) => {
		let tap = 0;
		let used = 0;
		let number = 0;
		slides.fill(0);
		for (const i of keyed.get(key)) {
			if (held[i] >= count) continue;
			const { direction } = slots[i];
			if (direction === null) tap = often[held[i]];
			else {
				slides[direction] = often[held[i]];
				used |= 1 << direction;
				number++;
			}
		}
		const limit = tap >= FREQUENT ? 0 : most;
		return REPAIR * mistakes(tap, slides, used) + TOO_MANY * Math.max(0, number - limit);
	};
	const costs = threes.map(cost);
	let now =
		costs.reduce((sum, value) => sum + value, 0) +
		[...keyed.keys()].reduce((sum, key) => sum + crowd(key), 0);
	let best = { value: Infinity };
	const pending = [];
	for (let step = 0; step < STEPS; step++) {
		const heat = HOT * (COLD / HOT) ** (step / STEPS);
		const one = Math.floor(random() * count);
		const two = Math.floor(random() * free);
		if (one === two) continue;
		const [from, to] = [slots[at[one]].key, slots[at[two]].key];
		const crowded = () => crowd(from) + (from === to ? 0 : crowd(to));
		const before = crowded();
		const swap = () => {
			[at[one], at[two]] = [at[two], at[one]];
			held[at[one]] = one;
			held[at[two]] = two;
		};
		swap();
		let change = crowded() - before;
		pending.length = 0;
		for (const i of touching[one]) {
			const value = cost(threes[i]);
			change += value - costs[i];
			pending.push(i, value);
		}
		if (two < count)
			for (const i of touching[two]) {
				const three = threes[i];
				if (three[0] === one || three[1] === one || three[2] === one) continue;
				const value = cost(three);
				change += value - costs[i];
				pending.push(i, value);
			}
		if (change > 0 && random() >= Math.exp(-change / heat)) {
			swap();
			continue;
		}
		now += change;
		for (let i = 0; i < pending.length; i += 2) costs[pending[i]] = pending[i + 1];
		if (now < best.value - 1e-9) best = { value: now, at: at.slice(0, count) };
	}
	return best;
}

/**
 * The best places found.
 * @param {Problem} problem The board to fill.
 * @param {number} [seed] Where the search starts.
 * @returns {{places: Map<string, object>, time: number}} The slot of each character, and the mean time of one.
 */
function arrange(problem, seed = 1) {
	let best = { value: Infinity };
	for (let i = 0; i < RESTARTS; i++) {
		const found = descend(problem, seeded(seed * RESTARTS + i));
		if (found.value < best.value) best = found;
	}
	const places = new Map(problem.characters.map((c, i) => [c, problem.slots[best.at[i]]]));
	return {
		places,
		time: score(problem.trigrams, (c) => places.get(c), problem.spaces)
	};
}

module.exports = { FREQUENT, MOST, arrange, frequencyOf, score, speed };
