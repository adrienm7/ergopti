// tools/test/tools-codegen/t-z/touch-arrange.test.cjs

/**
 * ==============================================================================
 * MODULE: Arrangement Search Behavior
 * DESCRIPTION:
 * arrange.cjs places characters where the model of the thumb writes them the
 * fastest. What a board costs is counted here a second time, slowly and from its
 * definition, and the best board of a small problem is found by trying them all.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const { load } = require('../helpers/memory-sandbox.cjs');
const { seeded } = require('../../../lib/seeded-random.cjs');
const { shuffle } = require('../../../codegen/touch-keyboard/annealing.cjs');
const { shared } = require('../../../codegen/touch-keyboard/thumb-model.cjs');
const { mistakes } = require('../../../codegen/touch-keyboard/slide-errors.cjs');
const {
	arrange,
	frequencyOf,
	score,
	speed
} = require('../../../codegen/touch-keyboard/arrange.cjs');

const SCRIPT = 'touch-keyboard/arrange.cjs';
const { Placing } = load(SCRIPT, { expose: ['Placing'] }).internals;
/** The three movements of a repair, and the cost of a slide too many, in ms. */
const REPAIR = 690;
const TOO_MANY = 20;

const near = (value, expected, message, within = 1e-9) =>
	assert.ok(Math.abs(value - expected) < within, `${message}: ${value} for ${expected}`);
const slot = (key, x, y, more = {}) => ({
	key,
	x,
	y,
	width: 9,
	direction: null,
	left: false,
	reach: 1,
	...more
});

/** Two keys under each thumb, three of them with slides, and a space for each thumb. */
const TWO_THUMBS = {
	slots: [
		slot(0, 0, 0, { left: true }),
		slot(1, 50, 5),
		slot(1, 50, 5, { direction: 2 }),
		slot(2, 14, 20, { left: true }),
		slot(2, 14, 20, { left: true, direction: 0 }),
		slot(2, 14, 20, { left: true, direction: 6 }),
		slot(3, 65, 22, { direction: 4 }),
		slot(3, 65, 22)
	],
	spaces: [slot(9, 20, 40, { left: true }), slot(9, 45, 41)]
};
const ONE_THUMB = {
	slots: TWO_THUMBS.slots.map((one) => ({ ...one, left: false })),
	spaces: [slot(9, 30, 40)]
};
const CHARACTERS = ['a', 'b', 'c', 'd', 'e'];
const TRIGRAMS = [
	['abc', 0.2],
	[' ab', 0.15],
	['b a', 0.12],
	['ab ', 0.11],
	['  c', 0.1],
	['aca', 0.09],
	['cc ', 0.08],
	['dba', 0.03],
	['a d', 0.02],
	['eee', 0.01]
];

/** What a placed board costs, counted from its definition. */
function costOf({ slots, spaces, trigrams }, placeOf) {
	const free = (last) => (spaces.length === 1 ? spaces[0] : spaces[last.left ? 1 : 0]);
	let cost = 0;
	for (const [text, share] of trigrams) {
		// Before the first character, the left thumb is taken as the last one.
		let last = { left: true };
		const [a, b, c] = [...text].map(
			(character) => (last = character === ' ' ? free(last) : slots[placeOf[character]])
		);
		cost += share * shared(a, b, c);
	}
	const often = (character) =>
		trigrams.reduce((sum, [text, share]) => sum + (text[2] === character ? share : 0), 0);
	for (const key of new Set(slots.map((one) => one.key))) {
		const on = Object.entries(placeOf).filter(([, at]) => slots[at].key === key);
		const slides = new Array(8).fill(0);
		let [tap, used, number] = [0, 0, 0];
		for (const [character, at] of on) {
			const { direction } = slots[at];
			if (direction === null) tap = often(character);
			else {
				slides[direction] = often(character);
				used |= 1 << direction;
				number++;
			}
		}
		// No slide around a touch above 3.5 %, three at most around the others.
		cost += REPAIR * mistakes(tap, slides, used);
		cost += TOO_MANY * Math.max(0, number - (tap >= 0.035 ? 0 : 3));
	}
	return cost;
}
const placed = ({ at }, characters) => Object.fromEntries(characters.map((c, i) => [c, at[i]]));

test('a word counts five characters', () => {
	assert.equal(speed(200), 60);
});

test('a character is as frequent as the threes it ends', () => {
	near(frequencyOf(TRIGRAMS, 'a'), 0.12 + 0.09 + 0.03, 'a');
	near(frequencyOf(TRIGRAMS, ' '), 0.11 + 0.08, 'the space');
	assert.equal(frequencyOf(TRIGRAMS, 'z'), 0);
});

test('the mean time is that of the threes by their share, the free thumb taking the space', () => {
	const [left, right] = TWO_THUMBS.spaces;
	const at = { a: TWO_THUMBS.slots[0], b: TWO_THUMBS.slots[1], c: TWO_THUMBS.slots[3] };
	const placeOf = (character) => at[character];
	const one = (text) => score([[text, 5]], placeOf, TWO_THUMBS.spaces);
	near(one('abc'), shared(at.a, at.b, at.c), 'no space');
	near(one('a b'), shared(at.a, right, at.b), 'after the left thumb');
	near(one('b a'), shared(at.b, left, at.a), 'after the right thumb');
	near(one('ab '), shared(at.a, at.b, left), 'at the end');
	near(one(' ca'), shared(right, at.c, at.a), 'at the beginning');
	near(one('  c'), shared(right, left, at.c), 'one after another');
	near(
		score(
			[
				['abc', 3],
				['cba', 1]
			],
			placeOf,
			TWO_THUMBS.spaces
		),
		(3 * shared(at.a, at.b, at.c) + shared(at.c, at.b, at.a)) / 4,
		'the mean'
	);
	const [bar] = ONE_THUMB.spaces;
	near(score([['a a', 1]], placeOf, [bar]), shared(at.a, bar, at.a), 'a single space bar');
	near(score([['b b', 1]], placeOf, [bar]), shared(at.b, bar, at.b), 'a single space bar');
});

const BOARDS = {
	'one thumb': ONE_THUMB,
	'two thumbs': TWO_THUMBS,
	'two thumbs over one bar': { ...TWO_THUMBS, spaces: ONE_THUMB.spaces }
};
for (const [name, board] of Object.entries(BOARDS)) {
	const problem = { ...board, trigrams: TRIGRAMS, characters: CHARACTERS };

	test(`${name}: each swap adds what counting everything again finds`, () => {
		const random = seeded(3);
		const placing = new Placing(problem, random);
		const cost = () => costOf(problem, placed(placing, CHARACTERS));
		let now = cost();
		near(placing.total(), now, 'at first', 1e-4);
		for (let i = 0; i < 400; i++) {
			const one = Math.floor(random() * CHARACTERS.length);
			const two = Math.floor(random() * board.slots.length);
			const change = placing.swap(one, two);
			near(change, cost() - now, `swap ${i}`, 1e-4);
			if (random() < 0.5) {
				placing.keep();
				now = cost();
			} else placing.exchange(one, two);
			near(placing.total(), now, `after swap ${i}`, 1e-4);
		}
	});
}

test('the best board of two thumbs is found', () => {
	const board = TWO_THUMBS;
	const problem = { ...board, trigrams: TRIGRAMS, characters: CHARACTERS };
	const { places } = arrange(problem);
	assert.deepEqual([...places.keys()], CHARACTERS);
	const index = Object.fromEntries(
		[...places].map(([character, one]) => [character, board.slots.indexOf(one)])
	);
	let least = Infinity;
	const place = (rest, placeOf) => {
		if (rest.length === 0) {
			least = Math.min(least, costOf(problem, placeOf));
			return;
		}
		for (let at = 0; at < board.slots.length; at++)
			if (!Object.values(placeOf).includes(at)) place(rest.slice(1), { ...placeOf, [rest[0]]: at });
	};
	place(CHARACTERS, {});
	near(costOf(problem, index), least, 'its cost', 1e-4);
});

test('a frequent touch has no slide around it, and no key more than three', () => {
	const slots = [null, 0, 2, 4, 6].map((direction) => slot(0, 0, 0, { direction }));
	/** What one key costs beyond its mistakes, its touch as frequent as said. */
	const extra = (share, slides) => {
		const characters = ['t', ...slides];
		const trigrams = [['ttt', share]];
		const placing = new Placing(
			{ slots, spaces: ONE_THUMB.spaces, trigrams, characters },
			() => 0.999
		);
		const used = slides.reduce((bits, _, i) => bits | (1 << (2 * i)), 0);
		return placing.crowd(0) - REPAIR * mistakes(share, new Array(8).fill(0), used);
	};
	near(extra(0.035, ['u']), 20, 'one slide around a frequent touch');
	near(extra(0.035, []), 0, 'a frequent touch alone');
	near(extra(0.0349, ['u', 'v', 'w']), 0, 'three slides around a rare touch');
	near(extra(0.0349, ['u', 'v', 'w', 'x']), 20, 'four of them');
});

test('the search reads the three thousand most frequent threes', () => {
	const trigrams = Array.from({ length: 3002 }, () => ['aaa', 1]);
	const { threes } = new Placing({ ...ONE_THUMB, trigrams, characters: ['a'] }, seeded(1));
	assert.equal(threes.length, 3000);
});

/** The module, its starts and its swaps in the hands of the test, which sees where each character is. */
function followed(anneal, seeds = []) {
	let at;
	return load(SCRIPT, {
		modules: {
			'../../lib/seeded-random.cjs': {
				seeded: (seed) => {
					seeds.push(seed);
					return seeded(seed);
				}
			},
			'./annealing.cjs': {
				shuffle: (list, random) => {
					at = list;
					shuffle(list, random);
				},
				anneal: (schedule, random, attempt) => anneal(schedule, attempt, () => [...at])
			}
		}
	}).exports;
}

test('six descents start one after another, each from an order of its own', () => {
	const [seeds, schedules, starts] = [[], [], []];
	followed((schedule, attempt, now) => {
		schedules.push(schedule);
		starts.push(now());
		attempt(() => true);
	}, seeds).arrange({ ...ONE_THUMB, trigrams: TRIGRAMS, characters: CHARACTERS });
	assert.deepEqual(seeds, [6, 7, 8, 9, 10, 11]);
	assert.deepEqual(schedules, new Array(6).fill({ steps: 60000, hot: 3, cold: 0.002 }));
	for (const [i, start] of starts.entries()) {
		const expected = ONE_THUMB.slots.map((_, one) => one);
		shuffle(expected, seeded(6 + i));
		assert.deepEqual(start, expected);
	}
});

test('a refused swap is taken back, and the first of the cheapest boards seen is kept', () => {
	for (const trigrams of [TRIGRAMS, []]) {
		const problem = { ...TWO_THUMBS, trigrams, characters: CHARACTERS };
		const cost = (at) => costOf(problem, placed({ at }, CHARACTERS));
		const choose = seeded(2);
		let best = { value: Infinity };
		const { places } = followed((_, attempt, now) => {
			for (let i = 0; i < 40; i++) {
				const before = now();
				const kept = i === 0 || choose() < 0.6;
				attempt((change) => {
					near(change, cost(now()) - cost(before), `swap ${i}`, 1e-4);
					return kept;
				});
				if (!kept) assert.deepEqual(now(), before);
				else if (cost(now()) < best.value - 1e-6) best = { value: cost(now()), at: now() };
			}
		}).arrange(problem);
		assert.deepEqual(
			[...places].map(([character, one]) => [character, problem.slots.indexOf(one)]),
			CHARACTERS.map((character, i) => [character, best.at[i]])
		);
	}
});

test('a board better by a tenth of a millisecond is better', () => {
	// From a far key to a near one, then to one hardly nearer.
	const slots = [slot(0, 90, 0), slot(1, 30, 0), slot(2, 29.9, 0)];
	const problem = { slots, spaces: [slot(9, 0, 0)], trigrams: [[' a ', 1]], characters: ['a'] };
	const times = slots.map((_, at) => costOf(problem, { a: at }));
	assert.ok(times[1] - times[2] > 1e-3 && times[1] - times[2] < 1);
	const { places } = followed((_, attempt, now) => {
		const reached = (at) => {
			while (now()[0] !== at) attempt(() => now()[0] === at);
		};
		reached(0);
		reached(1);
		reached(2);
	}).arrange(problem);
	assert.equal(places.get('a'), slots[2]);
});
