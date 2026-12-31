// tools/test/tools-codegen/a-g/arrange-search.test.cjs

/**
 * ==============================================================================
 * MODULE: Arrangement Search
 * DESCRIPTION:
 * Runs the search of the boards' letters on boards so small that every
 * arrangement can be tried: it must find the fastest one, and keep the rules that
 * are worth more than speed, which say how many slides a key may have.
 *
 * ROOT CAUSE ENCODED:
 * The search counts again only what a swap touches. A three counted twice, or left
 * with its old time after a refused swap, still ends on a board that looks right
 * and is slower than another one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const repoPaths = require('#paths');
const part = (name) => require(repoPaths.abs('tools.codegen', 'touch-keyboard', `${name}.cjs`));
const { arrange, score } = part('arrange');
const { DIRECTIONS } = part('thumb-model');

const slot = (key, x, more = {}) => ({
	key,
	x,
	y: 0,
	width: 6,
	direction: null,
	left: false,
	reach: 1,
	...more
});
const spaceBar = (left = false) => slot(-1, 20, { y: 15, left });
const side = (name) => DIRECTIONS.indexOf(name);

/** Every way to give each character a slot of its own. */
function* arrangements(characters, slots) {
	const [first, ...others] = characters;
	if (first === undefined) return yield [];
	for (const one of slots)
		for (const rest of arrangements(
			others,
			slots.filter((other) => other !== one)
		))
			yield [[first, one], ...rest];
}

/** The time of the fastest board of all. */
function fastest({ characters, slots, spaces, trigrams }) {
	let best = Infinity;
	for (const all of arrangements(characters, slots)) {
		const places = new Map(all);
		best = Math.min(
			best,
			score(trigrams, (c) => places.get(c), spaces)
		);
	}
	return best;
}

const WRITTEN = [
	['aba', 0.3],
	['b c', 0.2],
	[' ac', 0.15],
	['a d', 0.12],
	['cda', 0.1],
	['ddb', 0.08],
	['ab ', 0.05]
];
const KEYS = [0, 7, 19, 26, 41];

/** The time of the board the search gives. */
const timeOf = ({ trigrams, spaces }, { places }) => score(trigrams, (c) => places.get(c), spaces);

test('one thumb gets the fastest board of all', () => {
	const problem = {
		slots: KEYS.map((x, key) => slot(key, x)),
		spaces: [spaceBar()],
		trigrams: WRITTEN,
		characters: ['a', 'b', 'c', 'd']
	};
	const found = arrange(problem);
	const { places } = found;
	const time = timeOf(problem, found);
	assert.deepEqual([...places.keys()], problem.characters);
	assert.equal(new Set(places.values()).size, problem.characters.length);
	for (const place of places.values()) assert.ok(problem.slots.includes(place));
	assert.ok(Math.abs(time - fastest(problem)) < 1e-6, `${time} instead of ${fastest(problem)}`);
});

test('two thumbs get the fastest board of all, each with its own space', () => {
	const problem = {
		slots: KEYS.map((x, key) => slot(key, x, { left: x < 20 })),
		spaces: [spaceBar(true), spaceBar()],
		trigrams: WRITTEN,
		characters: ['a', 'b', 'c', 'd']
	};
	const time = timeOf(problem, arrange(problem));
	assert.ok(Math.abs(time - fastest(problem)) < 1e-6, `${time} instead of ${fastest(problem)}`);
});

/** A key with every slide asked for, then three far from it, this much from each other. */
const slidesOf = (names, apart) => [
	slot(0, 0),
	...names.map((name) => slot(0, 0, { direction: side(name) })),
	...[0, 1, 2].map((i) => slot(1 + i, 90 + apart * i))
];
const onSlides = (places) => [...places.values()].filter(({ direction }) => direction !== null);

test('a frequent letter has no slide around it, even when its neighbor would be nearer', () => {
	// « b » and « c » follow « a » alone: sliding from its key would be faster than going far.
	const trigrams = [
		['aba', 0.5],
		['aca', 0.5]
	];
	const slots = slidesOf(['n', 'e'], 10);
	const problem = { slots, spaces: [spaceBar()], trigrams, characters: ['a', 'b', 'c'] };
	const found = arrange(problem);
	const { places } = found;
	const { key } = places.get('a');
	const around = onSlides(places).filter((place) => place.key === key);
	assert.deepEqual(around, []);
	// The rule is what holds them back: the model alone would slide.
	const [touch, north, east] = slots;
	const near = new Map([
		['a', touch],
		['b', north],
		['c', east]
	]);
	assert.ok(score(trigrams, (c) => near.get(c), problem.spaces) < timeOf(problem, found));
});

test('no key takes more slides than it may', () => {
	// None is frequent enough to stand alone: one text of a hundred is made of them.
	const rare = ['b', 'c', 'd', 'e', 'f'];
	const problem = {
		slots: slidesOf(['n', 'e', 's', 'w'], 120),
		spaces: [spaceBar()],
		trigrams: [['   ', 0.99], ...['bcd', 'cde', 'def', 'efb', 'fbc'].map((text) => [text, 0.002])],
		characters: rare
	};
	const held = arrange(problem);
	assert.equal(onSlides(held.places).length, 3);
	const together = problem.slots.filter(({ key }) => key === 0);
	const all = new Map(rare.map((character, i) => [character, together[i]]));
	assert.ok(
		timeOf(problem, { places: all }) < timeOf(problem, held),
		'the model alone would take a fourth one'
	);
	assert.deepEqual(arrange(problem), held, 'the same data give the same board');
});
