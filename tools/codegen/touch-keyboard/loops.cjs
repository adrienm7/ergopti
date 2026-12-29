// tools/codegen/touch-keyboard/loops.cjs

/**
 * ==============================================================================
 * MODULE: Letters In Loops
 * DESCRIPTION:
 * Gives each letter a loop around a circle where the finger rests: the side it
 * leaves by, and how far it turns, either way, before it comes back. The finger
 * never has to lift, so a word is one line.
 *
 * FEATURES & RATIONALE:
 * 1. A loop named by its first direction and its curl, drawn without lifting, is in
 *    K. Perlin's US 5764794 (granted in 1998, shown as expired) and in Quikwriting
 *    (UIST 1998). The number of sides, the turns and the letters are computed here.
 * 2. No study times such loops with a finger. A loop costs its length, a bend between
 *    two letters costs the arc it adds, and a side read as its neighbor costs what
 *    slide-errors.cjs says. The costs rank arrangements and promise no speed.
 * ==============================================================================
 */

'use strict';

const { seeded } = require('../../lib/seeded-random.cjs');
const { REPAIR, outside } = require('./slide-errors.cjs');

/** The sides around the circle; `compare` says why six. */
const SIDES = 6;
/** Every length is in radii of the resting circle. A finger turns this far from the middle. */
const RING = 1.6;
/** How long one radius takes, in ms: a guess, about nine centimeters a second. */
const RADIUS_MS = 60;
/** A loop crosses the circle twice, and each crossing may be read as its neighbor. */
const CROSSINGS = 2;
const SPACE = ' ';
const SEED = 1;
const RESTARTS = 8;
const STEPS = 40000;
/** The temperatures of the search, in ms for one character. */
const HOT = 20;
const COLD = 0.01;

/** The turns to each side that `count` loops need, the shorter ones first. */
const turnsFor = (count, sides) => Math.ceil((count / sides - 1) / 2);

/** Every loop: its side, clockwise from the top, and its turn in sides, clockwise above zero. */
const loopsOf = (sides, most) =>
	Array.from({ length: sides * (2 * most + 1) }, (_, i) => ({
		side: Math.floor(i / (2 * most + 1)),
		turn: (i % (2 * most + 1)) - most
	}));

/** What a loop costs alone, in ms. */
const length = ({ turn }, sides) => RADIUS_MS * RING * (2 + (Math.abs(turn) * 2 * Math.PI) / sides);

/** What the bend between two loops costs, in ms: nothing when the finger goes straight through the middle. */
function bend(from, to, sides) {
	const comesFrom = from.side + from.turn;
	const off = Math.abs(((to.side - comesFrom) / sides) % 1);
	const aside = Math.abs(0.5 - Math.min(off, 1 - off));
	return RADIUS_MS * aside * 2 * Math.PI;
}

/** How often each character, and each two of them without a space between, are written. */
function pairsOf(trigrams, characters) {
	const at = new Map(characters.map((character, i) => [character, i]));
	const once = new Float64Array(characters.length);
	const pairs = new Map();
	for (const [text, share] of trigrams) {
		const [, before, last] = text;
		if (!at.has(last)) continue;
		once[at.get(last)] += share;
		if (before === SPACE || !at.has(before)) continue;
		const key = at.get(before) * characters.length + at.get(last);
		pairs.set(key, (pairs.get(key) ?? 0) + share);
	}
	return {
		once,
		pairs: [...pairs].map(([key, share]) => [
			Math.floor(key / characters.length),
			key % characters.length,
			share
		])
	};
}

/**
 * The letter of each loop.
 * @param {[string, number][]} trigrams What is written, three characters at a time.
 * @param {string[]} characters What to place, no more than the loops there are.
 * @param {number} [sides] How many sides the circle has.
 * @returns {{sides: number, most: number, texts: (string|null)[], cost: number, alone: number, turn: number}} The
 *   characters in the order of `loopsOf`; what one costs in ms with its mistakes, the turns of a mean one.
 */
function arrange(trigrams, characters, sides = SIDES) {
	const most = turnsFor(characters.length, sides);
	const loops = loopsOf(sides, most);
	const { once, pairs } = pairsOf(trigrams, characters);
	const whole = once.reduce((sum, share) => sum + share, 0);
	const alone = loops.map((loop) => length(loop, sides) / whole);
	const bends = loops.map((from) => loops.map((to) => bend(from, to, sides) / whole));
	const touching = characters.map((_, i) => pairs.filter(([a, b]) => a === i || b === i));
	const costOf = (at, i, aside) =>
		(i < once.length ? once[i] * alone[at[i]] : 0) +
		(touching[i] ?? []).reduce(
			(sum, [a, b, share]) =>
				a === aside || b === aside ? sum : sum + share * bends[at[a]][at[b]],
			0
		);
	const both = (at, one, two) => costOf(at, one) + costOf(at, two, one);
	let best = { cost: Infinity };
	for (let start = 0; start < RESTARTS; start++) {
		const random = seeded(SEED * RESTARTS + start);
		const at = loops.map((_, i) => i);
		for (let i = at.length - 1; i > 0; i--) {
			const j = Math.floor(random() * (i + 1));
			[at[i], at[j]] = [at[j], at[i]];
		}
		const swap = (one, two) => ([at[one], at[two]] = [at[two], at[one]]);
		for (let step = 0; step < STEPS; step++) {
			const heat = HOT * (COLD / HOT) ** (step / STEPS);
			const one = Math.floor(random() * characters.length);
			const two = Math.floor(random() * loops.length);
			if (one === two) continue;
			const before = both(at, one, two);
			swap(one, two);
			const change = both(at, one, two) - before;
			if (change > 0 && random() >= Math.exp(-change / heat)) swap(one, two);
		}
		const cost =
			once.reduce((sum, share, i) => sum + share * alone[at[i]], 0) +
			pairs.reduce((sum, [a, b, share]) => sum + share * bends[at[a]][at[b]], 0);
		if (cost < best.cost - 1e-9) best = { cost, at };
	}
	const texts = loops.map(() => null);
	characters.forEach((character, i) => (texts[best.at[i]] = character));
	const turn = once.reduce((sum, share, i) => sum + share * Math.abs(loops[best.at[i]].turn), 0);
	return {
		sides,
		most,
		texts,
		cost: best.cost + REPAIR * CROSSINGS * outside(360 / sides),
		missed: CROSSINGS * outside(360 / sides),
		turn: turn / whole
	};
}

/** The same letters around circles of four to eight sides: the least cost is the one kept. */
const compare = (trigrams, characters) =>
	[4, 5, 6, 7, 8].map((sides) => arrange(trigrams, characters, sides));

/**
 * The digits and the signs, in the order given: straight out and back first, then the shorter turns.
 * @param {string[]} signs The digits first.
 * @returns {(string|null)[]} In the order of `loopsOf`.
 */
function signsOf(signs, most) {
	const loops = loopsOf(SIDES, most);
	const order = loops
		.map((loop, i) => ({ ...loop, i }))
		.sort((a, b) => Math.abs(a.turn) - Math.abs(b.turn) || b.turn - a.turn || a.side - b.side);
	const texts = loops.map(() => null);
	signs.forEach((sign, n) => (texts[order[n].i] = sign));
	return texts;
}

module.exports = { SIDES, arrange, compare, loopsOf, signsOf };
