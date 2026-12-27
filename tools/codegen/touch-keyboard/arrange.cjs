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
/** No character: a space is -1 in a three. */
const NOBODY = -2;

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

/** The time of each three slots, once for all of them: a swap then only reads. */
function timesOf(slots) {
	const many = slots.length;
	const times = new Float32Array(many ** 3);
	for (let a = 0; a < many; a++)
		for (let b = 0; b < many; b++)
			for (let c = 0; c < many; c++)
				times[(a * many + b) * many + c] = shared(slots[a], slots[b], slots[c]);
	return times;
}

/** The characters on their slots, and what they cost there. */
class Placing {
	constructor({ slots, spaces, trigrams, characters, most = MOST }, random) {
		Object.assign(this, { slots, most, free: slots.length, count: characters.length });
		this.all = [...slots, ...spaces];
		this.oneSpace = spaces.length === 1;
		this.times = timesOf(this.all);
		const indexOf = new Map(characters.map((character, i) => [character, i]));
		this.threes = trigrams
			.slice(0, READ)
			.map(([text, share]) => [
				...[...text].map((c) => (c === SPACE ? -1 : indexOf.get(c))),
				share
			]);
		this.touching = characters.map(() => []);
		this.threes.forEach((three, i) => {
			for (const c of new Set(three.slice(0, 3))) if (c >= 0) this.touching[c].push(i);
		});
		this.often = characters.map((character) => frequencyOf(trigrams, character));
		this.keyed = Map.groupBy(
			slots.map((_, i) => i),
			(i) => slots[i].key
		);
		this.slides = new Array(DIRECTIONS.length);
		this.pending = [];
		this.shuffle(random);
		this.costs = this.threes.map((three) => this.cost(three));
	}

	/** Characters first, then nothing: every slot holds one of them. */
	shuffle(random) {
		const at = Int32Array.from({ length: this.free }, (_, i) => i);
		for (let i = this.free - 1; i > 0; i--) {
			const j = Math.floor(random() * (i + 1));
			[at[i], at[j]] = [at[j], at[i]];
		}
		this.at = at;
		this.held = new Int32Array(this.free);
		for (let i = 0; i < this.free; i++) this.held[at[i]] = i;
	}

	spaceFor(slot) {
		if (this.oneSpace) return this.free;
		return this.all[slot].left ? this.free + 1 : this.free;
	}

	/** What one three of characters takes, by its share. */
	cost([a, b, c, share]) {
		const { at, all, times } = this;
		const first = a < 0 ? this.spaceFor(0) : at[a];
		const second = b < 0 ? this.spaceFor(first) : at[b];
		const third = c < 0 ? this.spaceFor(second) : at[c];
		return share * times[(first * all.length + second) * all.length + third];
	}

	/** What the slides of a key cost: the mistakes they bring, and being too many. */
	crowd(key) {
		const { held, often, slides, slots } = this;
		let tap = 0;
		let used = 0;
		let number = 0;
		slides.fill(0);
		for (const i of this.keyed.get(key)) {
			if (held[i] >= this.count) continue;
			const { direction } = slots[i];
			if (direction === null) tap = often[held[i]];
			else {
				slides[direction] = often[held[i]];
				used |= 1 << direction;
				number++;
			}
		}
		const limit = tap >= FREQUENT ? 0 : this.most;
		return REPAIR * mistakes(tap, slides, used) + TOO_MANY * Math.max(0, number - limit);
	}

	/** What everything costs. */
	total() {
		return (
			this.costs.reduce((sum, value) => sum + value, 0) +
			[...this.keyed.keys()].reduce((sum, key) => sum + this.crowd(key), 0)
		);
	}

	exchange(one, two) {
		const { at, held } = this;
		[at[one], at[two]] = [at[two], at[one]];
		held[at[one]] = one;
		held[at[two]] = two;
	}

	/** Counts again the threes of a character, those of another one aside, and returns what they add. */
	recount(character, aside) {
		let change = 0;
		for (const i of this.touching[character]) {
			const three = this.threes[i];
			if (three[0] === aside || three[1] === aside || three[2] === aside) continue;
			const value = this.cost(three);
			change += value - this.costs[i];
			this.pending.push(i, value);
		}
		return change;
	}

	/** Swaps two of them and returns what it adds; `keep` or a second exchange must follow. */
	swap(one, two) {
		const { at, slots } = this;
		const [from, to] = [slots[at[one]].key, slots[at[two]].key];
		const crowded = () => this.crowd(from) + (from === to ? 0 : this.crowd(to));
		const before = crowded();
		this.exchange(one, two);
		let change = crowded() - before;
		this.pending.length = 0;
		change += this.recount(one, NOBODY);
		if (two < this.count) change += this.recount(two, one);
		return change;
	}

	keep() {
		const { costs, pending } = this;
		for (let i = 0; i < pending.length; i += 2) costs[pending[i]] = pending[i + 1];
	}
}

/** One descent from a start of its own. */
function descend(problem, random) {
	const placing = new Placing(problem, random);
	const { count, free } = placing;
	let now = placing.total();
	let best = { value: Infinity };
	for (let step = 0; step < STEPS; step++) {
		const heat = HOT * (COLD / HOT) ** (step / STEPS);
		const one = Math.floor(random() * count);
		const two = Math.floor(random() * free);
		if (one === two) continue;
		const change = placing.swap(one, two);
		if (change > 0 && random() >= Math.exp(-change / heat)) {
			placing.exchange(one, two);
			continue;
		}
		now += change;
		placing.keep();
		if (now < best.value - 1e-9) best = { value: now, at: placing.at.slice(0, count) };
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

module.exports = { arrange, frequencyOf, score, speed };
