// tools/test/tools-codegen/t-z/touch-loops.test.cjs

/**
 * ==============================================================================
 * MODULE: Letters In Loops Behavior
 * DESCRIPTION:
 * loops.cjs gives each letter a side of a circle and a turn. What an arrangement
 * costs is counted here a second time from its definition, and the best one of a
 * small problem is found by trying them all.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { seeded } = require('../../../lib/seeded-random.cjs');
const { shuffle } = require('../../../codegen/touch-keyboard/annealing.cjs');
const { outside } = require('../../../codegen/touch-keyboard/slide-errors.cjs');
const loops = require('../../../codegen/touch-keyboard/loops.cjs');

const near = (value, expected, message, within = 1e-9) =>
	assert.ok(Math.abs(value - expected) < within, `${message}: ${value} for ${expected}`);

/** A radius takes 60 ms and a finger turns at 1.6 of them from the middle: out, along the arc, back. */
const alone = ({ turn }, sides) => 60 * 1.6 * (2 + (Math.abs(turn) * 2 * Math.PI) / sides);
/** Between two loops, the finger bends by what lies between straight through and the way it takes. */
function bend(from, to, sides) {
	const degrees = (360 * (to.side - from.side - from.turn)) / sides;
	const between = Math.abs((((degrees % 360) + 540) % 360) - 180);
	return (60 * Math.PI * (180 - between)) / 180;
}

/** What one character costs with its loop and the bend before it, without its mistakes. */
function costOf(trigrams, placeOf, all, sides) {
	let [cost, whole] = [0, 0];
	for (const [[, before, last], share] of trigrams) {
		if (!(last in placeOf)) continue;
		whole += share;
		cost += share * alone(all[placeOf[last]], sides);
		if (before in placeOf) cost += share * bend(all[placeOf[before]], all[placeOf[last]], sides);
	}
	return cost / whole;
}
/** The same module, its search leaving the letters in the order given. */
const still = load('touch-keyboard/loops.cjs', {
	modules: { './annealing.cjs': { shuffle: () => {}, anneal: () => {} } }
}).exports;
const placeIn = (texts, characters) =>
	Object.fromEntries(characters.map((character) => [character, texts.indexOf(character)]));

test('the loops go by side, each from the longest turn back to the longest one forward', () => {
	assert.deepEqual(loops.loopsOf(2, 1), [
		{ side: 0, turn: -1 },
		{ side: 0, turn: 0 },
		{ side: 0, turn: 1 },
		{ side: 1, turn: -1 },
		{ side: 1, turn: 0 },
		{ side: 1, turn: 1 }
	]);
	assert.equal(loops.loopsOf(6, 3).length, 42);
	assert.deepEqual(loops.loopsOf(3, 0).at(-1), { side: 2, turn: 0 });
});

const TRIGRAMS = [
	['xab', 0.3],
	['bba', 0.25],
	['ab ', 0.5],
	['a c', 0.2],
	['cad', 0.15],
	['?dc', 0.12],
	['a?b', 0.1],
	['ee?', 0.4],
	['ace', 0.05]
];

for (const [characters, sides, most] of [
	[['a', 'b', 'c', 'd'], 4, 0],
	[['a', 'b', 'c', 'd', 'e'], 4, 1]
])
	test(`the best arrangement of ${characters.length} letters around ${sides} sides is found`, () => {
		const found = loops.arrange(TRIGRAMS, characters, sides);
		assert.deepEqual([found.sides, found.most], [sides, most]);
		const all = loops.loopsOf(sides, most);
		assert.equal(found.texts.length, all.length);
		assert.deepEqual(found.texts.filter(Boolean).sort(), characters);
		assert.equal(
			found.texts.filter((text) => text === null).length,
			all.length - characters.length
		);
		const placeOf = placeIn(found.texts, characters);
		let least = Infinity;
		const place = (rest, chosen) => {
			if (rest.length === 0) {
				least = Math.min(least, costOf(TRIGRAMS, chosen, all, sides));
				return;
			}
			for (let at = 0; at < all.length; at++)
				if (!Object.values(chosen).includes(at)) place(rest.slice(1), { ...chosen, [rest[0]]: at });
		};
		// The first letter has one side only: turning the whole circle costs nothing.
		for (let at = 0; at <= 2 * most; at++) place(characters.slice(1), { [characters[0]]: at });
		near(costOf(TRIGRAMS, placeOf, all, sides), least, 'the cost of its letters');
		const missed = 2 * outside(360 / sides);
		near(found.missed, missed, 'two crossings may be missed');
		near(found.cost, least + 690 * missed, 'its cost');
		const turns = TRIGRAMS.filter(([text]) => text[2] in placeOf);
		const whole = turns.reduce((sum, [, share]) => sum + share, 0);
		near(
			found.turn,
			turns.reduce((sum, [text, share]) => sum + share * Math.abs(all[placeOf[text[2]]].turn), 0) /
				whole,
			'the mean turn'
		);
	});

/** The same module, its starts and its swaps in the hands of the test, which sees where each letter is. */
function followed(shuffle, anneal) {
	let at;
	return load('touch-keyboard/loops.cjs', {
		modules: {
			'./annealing.cjs': {
				shuffle: (list) => {
					at = list;
					shuffle(list);
				},
				anneal: (_, random, attempt) => anneal(attempt, () => [...at])
			}
		}
	}).exports;
}
const asPlaces = (at, characters) => Object.fromEntries(characters.map((c, i) => [c, at[i]]));

test('each swap adds what counting everything again finds', () => {
	const characters = ['a', 'b', 'c', 'd', 'e'];
	const random = seeded(5);
	const all = loops.loopsOf(3, 1);
	const cost = (at) => costOf(TRIGRAMS, asPlaces(at, characters), all, 3);
	const moved = new Set();
	let withoutFirst = 0;
	const { arrange } = followed(
		(list) => shuffle(list, random),
		(attempt, now) => {
			for (let i = 0; i < 60; i++) {
				const before = now();
				const kept = random() < 0.5;
				let change;
				attempt((value) => {
					change = value;
					near(value, cost(now()) - cost(before), `swap ${i}`);
					const swapped = now().flatMap((place, one) => (place === before[one] ? [] : [one]));
					swapped.forEach((one) => moved.add(one));
					if (swapped.length > 0 && !swapped.includes(0)) withoutFirst++;
					return kept;
				});
				assert.equal(typeof change, 'number');
				if (!kept) assert.deepEqual(now(), before);
			}
		}
	);
	arrange(TRIGRAMS, characters, 3);
	assert.deepEqual([...moved].sort(), [0, 1, 2, 3, 4, 5, 6, 7, 8]);
	assert.ok(withoutFirst > 100, 'any letter may move');
});

test('the bend between two loops is what they lack to go straight through', () => {
	// Twenty-one letters around three sides, so that a loop may turn the whole circle; two of them are written.
	const letters = Array.from({ length: 21 }, (_, i) => String.fromCharCode(97 + i));
	const all = loops.loopsOf(3, 3);
	let order;
	const { arrange } = followed(
		(list) => list.splice(0, 21, ...order),
		() => {}
	);
	for (let from = 0; from < 21; from++)
		for (let to = 0; to < 21; to++) {
			if (from === to) continue;
			order = [from, to, ...all.keys().filter((at) => at !== from && at !== to)];
			near(
				arrange([['xab', 1]], letters, 3).cost - 690 * 2 * outside(120),
				alone(all[to], 3) + bend(all[from], all[to], 3),
				`from ${from} to ${to}`
			);
		}
});

test('the cheapest of the eight starts is kept, whatever the sides and the turns', () => {
	const characters = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
	const random = seeded(9);
	const trigrams = [...TRIGRAMS, ['aaf', 0.3], ['afg', 0.2], ['xga', 0.25]];
	for (const sides of [2, 3, 5]) {
		const [costs, starts] = [[], []];
		const { arrange } = followed(
			(list) => {
				shuffle(list, random);
				starts.push([...list]);
			},
			() => {}
		);
		const found = arrange(trigrams, characters, sides);
		const all = loops.loopsOf(sides, found.most);
		for (const at of starts) costs.push(costOf(trigrams, asPlaces(at, characters), all, sides));
		assert.equal(costs.length, 8);
		const least = Math.min(...costs);
		near(found.cost, least + 690 * 2 * outside(360 / sides), `${sides} sides`);
		const best = starts[costs.indexOf(least)];
		assert.deepEqual(
			characters.map((character) => found.texts.indexOf(character)),
			best.slice(0, 7)
		);
	}
});

test('a start better by a tenth of a millisecond is better', () => {
	let start = 0;
	const { arrange } = followed(
		// The rare letter turns at first, then goes straight like the frequent one.
		(list) => {
			if (start++ === 0) list.splice(0, 9, 1, 0, 4, 2, 3, 5, 6, 7, 8);
			else list.splice(0, 9, 1, 4, 0, 2, 3, 5, 6, 7, 8);
		},
		() => {}
	);
	const letters = ['a', 'b', 'c', 'd'];
	const { texts } = arrange(
		[
			['xxa', 0.999],
			['xxb', 0.0005]
		],
		letters,
		3
	);
	assert.equal(texts.indexOf('b'), 4);
});

test('the circle has six sides, compared with four to eight of them', () => {
	assert.equal(loops.SIDES, 6);
	const letters = ['a', 'b'];
	const compared = still.compare(TRIGRAMS, letters);
	assert.deepEqual(
		compared.map(({ sides }) => sides),
		[4, 5, 6, 7, 8]
	);
	assert.deepEqual(compared[2], still.arrange(TRIGRAMS, letters));
});

test('the turns are the fewest that give each letter a loop', () => {
	const most = (count) =>
		still.arrange(
			[['xx0', 1]],
			Array.from({ length: count }, (_, i) => String(i)),
			4
		).most;
	assert.deepEqual([most(4), most(5), most(12), most(13)], [0, 1, 1, 2]);
});

test('signs go straight out and back first, then turn less, with the clock before against it', () => {
	const signs = [...'0123456789+-*/='];
	const texts = loops.signsOf(signs, 1);
	const all = loops.loopsOf(6, 1);
	const at = (side, turn) =>
		texts[all.findIndex((loop) => loop.side === side && loop.turn === turn)];
	assert.deepEqual([0, 1, 2, 3, 4, 5].map((side) => at(side, 0)).join(''), '012345');
	assert.deepEqual([0, 1, 2, 3, 4, 5].map((side) => at(side, 1)).join(''), '6789+-');
	assert.deepEqual(
		[0, 1, 2, 3, 4, 5].map((side) => at(side, -1)),
		['*', '/', '=', null, null, null]
	);
});

test('eight descents start one after another, and the first of equal arrangements is kept', () => {
	const [seeds, schedules] = [[], []];
	const { exports } = load('touch-keyboard/loops.cjs', {
		modules: {
			'../../lib/seeded-random.cjs': { seeded: (seed) => seeds.push(seed) },
			'./annealing.cjs': {
				// Each start turns the circle by one side more: all of them cost the same.
				shuffle: (at) => at.unshift(...at.splice(-(seeds.length - 1))),
				anneal: (schedule) => schedules.push(schedule)
			}
		}
	});
	const { texts } = exports.arrange(TRIGRAMS, ['a', 'b', 'c', 'd'], 8);
	assert.deepEqual(seeds, [8, 9, 10, 11, 12, 13, 14, 15]);
	assert.deepEqual(schedules, new Array(8).fill({ steps: 40000, hot: 20, cold: 0.01 }));
	assert.deepEqual(texts, ['a', 'b', 'c', 'd', null, null, null, null]);
});
