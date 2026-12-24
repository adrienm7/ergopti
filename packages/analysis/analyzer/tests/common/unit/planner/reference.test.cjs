// packages/analysis/analyzer/tests/common/unit/planner/reference.test.cjs

/**
 * ==============================================================================
 * MODULE: Ways of Typing Against a Plain Reference
 * DESCRIPTION:
 * Holds the planner of the layout analysis engine to a second implementation,
 * the tests' own, written from the « Ways of typing »
 * section of the layout analysis document, on seeded tiny layouts and texts.
 *
 * WHAT IS CHECKED:
 * 1. Choice: on seeded tiny layouts whose characters have one to four ways, the
 *    way typingPlan() chooses between every two neighbours is the one an
 *    exhaustive reference finds, skipgrams included.
 * 2. Cost: the access weight at which two ways cost the same is worked out from
 *    the reference; the engine changes its choice there and nowhere else, so
 *    each cost holds to PROBE_GAP and not only its order.
 * 3. Stream: the key bigrams, trigrams and presses of keyNgrams() are those of
 *    the reference's split of each n-gram over the ways used.
 * 4. Boards: the same on the ortholinear board and on a split one whose thumbs
 *    type letters (thumb SFBs, a space on a thumb key).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadAnalysis, createChecks } = require('../lib/layout_analysis_modules.cjs');
const { SEPARATOR, referencePlan } = require('../lib/analysis_planner_reference.cjs');
const { seeded } = require('../lib/analysis_session_oracle.cjs');

const check = createChecks('planner: reference');

// Relative gap allowed between two orders of the same float sums.
const FLOAT_TOLERANCE = 1e-9;
// How far on each side of a worked-out break-even weight the choice is read.
const PROBE_GAP = 1e-6;
// Seeded cases per board, and the break-even weights probed in each.
const CASES = 7;
const PROBES_PER_CASE = 12;
// A run that probes fewer break-even weights than this proves too little.
const LEAST_PROBES = 30;

// Weights that all differ, so no term of a cost can stand for another.
const WEIGHTS = {
	sfb: 5.1,
	sfs: 3.3,
	sfb_distance: 0.26,
	lsb: 2.2,
	scissors: 3.7,
	half_scissors: 1.1,
	pinky_ring: 0.94,
	row_jump: 2.5,
	redirect: 1.5,
	redirect_bad: 2.9,
	roll_in: 1.3,
	roll_out: 0.6,
	roll3_in: 1.7,
	roll3_out: 0.8,
	alternation: 0.45,
	home_row: 0.35,
	distance: 0.12,
	pinky_load: 0.31,
	outer_column: 1.9
};
const SFB_GRADES = { same_row: 0.9, one_row: 1.2, two_rows: 2.1 };
const FINGER_KEYS = (
	'KeyQ KeyW KeyE KeyR KeyT KeyY KeyU KeyI KeyO KeyP BracketRight KeyA KeyS KeyD KeyF KeyG ' +
	'KeyH KeyJ KeyK KeyL Semicolon Quote KeyZ KeyX KeyC KeyV KeyB KeyN KeyM Comma Period Slash'
).split(' ');
const SPLIT_FINGER_KEYS = FINGER_KEYS.filter((code) => code !== 'BracketRight');
const LETTERS = Array.from('abcdefg');
const UNTYPED = '?';

const { engine, data } = loadAnalysis({
	change(changed) {
		Object.assign(changed.weights, WEIGHTS);
		Object.assign(changed.grades.sfb, SFB_GRADES);
	}
});

// ==============================
// ======= 1/ Seeded cases ======
// ==============================

/**
 * A layout of LETTERS on seeded keys: each letter has a base key, and most a
 * second to fourth way on another key, on Shift, on AltGr or behind a dead key.
 */
function randomLayout(random, id, codes, spaceCode) {
	const free = codes.slice();
	const takeKey = () => free.splice(Math.floor(random() * free.length), 1)[0];
	const rows = { [spaceCode]: [' ', null, null, null] };
	const dead = { ring: { ' ': '°' }, bar: { [LETTERS[0]]: { dead: 'ring' }, ' ': '-' } };
	const place = (cell, level) => {
		const code = takeKey();
		rows[code] = [null, null, null, null];
		rows[code][level] = cell;
	};
	for (const char of LETTERS) place(char, 0);
	place({ dead: 'ring' }, random() < 0.5 ? 0 : 2);
	place({ dead: 'bar' }, 0);
	for (const char of LETTERS) {
		const extra = Math.floor(random() * 4);
		for (let i = 0; i < extra; i++) {
			const kind = random();
			if (kind < 0.7) place(char, Math.floor(kind * 5.7));
			else dead.ring[LETTERS[Math.floor(random() * LETTERS.length)]] = char;
		}
	}
	return { id, name: id, rows, dead };
}

/** A seeded text: short lines of letters, spaces and a character no key types. */
function randomText(random) {
	const lines = [];
	for (let i = 0; i < 9; i++) {
		let line = '';
		const length = 1 + Math.floor(random() * 12);
		for (let j = 0; j < length; j++) {
			const pick = random();
			if (pick < 0.08) line += ' ';
			else if (pick < 0.12) line += UNTYPED;
			else line += LETTERS[Math.floor(random() * LETTERS.length)];
		}
		lines.push(line);
	}
	return lines.join('\n');
}

/** Asserts two counts by key n-gram are the same, to rounding. */
function sameCounts(actual, expected, what) {
	// An n-gram no way types has no entry, not one of 0.
	assert.deepEqual(Array.from(actual.keys()).sort(), Array.from(expected.keys()).sort(), what);
	for (const [id, b] of expected) {
		const a = actual.get(id);
		assert.ok(Math.abs(a - b) <= FLOAT_TOLERANCE * Math.max(1, b), `${what} ${id}: ${a}, not ${b}`);
	}
}

/** keyNgrams()'s counts under the reference's ids. */
function engineStream(layout, ngrams, keyboard) {
	const found = engine.keyNgrams(layout, ngrams, { keyboard });
	const base = found.KEY_BASE;
	const presses = new Map();
	found.presses.forEach((n, k) => n > 0 && presses.set(String(k), n));
	return {
		presses,
		bigrams: new Map(
			Array.from(found.bigrams, ([id, n]) => [
				[Math.floor(id / base), id % base].join(SEPARATOR),
				n
			])
		),
		trigrams: new Map(
			Array.from(found.trigrams, ([id, n]) => {
				const pair = Math.floor(id / base);
				return [[Math.floor(pair / base), pair % base, id % base].join(SEPARATOR), n];
			})
		)
	};
}

const BOARDS = [
	{ keyboard: 'ortho', codes: FINGER_KEYS, space: 'Space', seed: 100 },
	{
		keyboard: 'corne',
		codes: SPLIT_FINGER_KEYS.concat(['Convert', 'KanaMode']),
		space: 'Space',
		seed: 200
	},
	{
		keyboard: 'corne',
		codes: SPLIT_FINGER_KEYS.concat(['KanaMode', 'NonConvert']),
		space: 'Convert',
		seed: 300
	}
];

for (const { keyboard, codes, space, seed } of BOARDS) {
	const label = `${keyboard}, the space on ${space}`;
	const cases = [];
	for (let i = 0; i < CASES; i++) {
		const random = seeded(seed + i);
		const layout = randomLayout(random, `case-${seed + i}`, codes, space);
		const text = randomText(random);
		const ngrams = engine.prepareNgrams(engine.ngramsFromText(text));
		const access = engine.accessWeights();
		const plan = engine.typingPlan(layout, ngrams, { keyboard });
		cases.push({
			random,
			layout,
			text,
			ngrams,
			access,
			plan,
			model: referencePlan(plan, text, new Set([space]), data)
		});
	}

	check(`${label}: the choice between every two neighbours`, () => {
		for (const { layout, plan, model, access, text } of cases) {
			const typed = Array.from(new Set(Array.from(text))).filter((char) => char !== '\n');
			for (const char of model.several.filter((c) => typed.includes(c)))
				for (const before of [null, ...typed])
					for (const after of [null, ...typed])
						assert.equal(
							plan.choose(before, char, after),
							model.choose(before, char, after, access),
							`${layout.id}: ${before} ${char} ${after}`
						);
		}
	});

	check(`${label}: the access weight two ways break even at`, () => {
		let probes = 0;
		for (const { random, layout, ngrams, model, access, text } of cases) {
			const typed = Array.from(new Set(Array.from(text))).filter((char) => char !== '\n');
			const chars = model.several.filter((c) => typed.includes(c));
			if (chars.length === 0) continue;
			for (let i = 0; i < PROBES_PER_CASE; i++) {
				const pick = (list) => list[Math.floor(random() * list.length)];
				const [before, char, after] = [pick([null, ...typed]), pick(chars), pick([null, ...typed])];
				for (const id of engine.ACCESS_WEIGHTS) {
					// Each cost is a line in the weight: its value at 0 and its slope.
					const at = (value) => model.costs(before, char, after, { ...access, [id]: value });
					const [zero, unit] = [at(0), at(1)];
					const slopes = unit.map((cost, j) => cost - zero[j]);
					const free = zero.map((cost, j) => (slopes[j] < 1 ? cost : Infinity));
					const paid = zero.map((cost, j) => (slopes[j] < 1 ? Infinity : cost));
					const even = (Math.min(...free) - Math.min(...paid)) / 100;
					if (!Number.isFinite(even) || even <= PROBE_GAP) continue;
					probes += 1;
					const chosenAt = (value) =>
						engine
							.typingPlan(layout, ngrams, { keyboard, weights: { [id]: value } })
							.choose(before, char, after);
					const context = `${layout.id}: ${before} ${char} ${after}, ${id} ${even}`;
					assert.equal(chosenAt(even - PROBE_GAP), paid.indexOf(Math.min(...paid)), context);
					assert.equal(chosenAt(even + PROBE_GAP), free.indexOf(Math.min(...free)), context);
				}
			}
		}
		assert.ok(probes >= LEAST_PROBES, `only ${probes} break-even weights`);
	});

	check(`${label}: the key stream`, () => {
		for (const { layout, ngrams, model, access } of cases) {
			const actual = engineStream(layout, ngrams, keyboard);
			const expected = model.stream(access);
			for (const part of ['presses', 'bigrams', 'trigrams'])
				sameCounts(actual[part], expected[part], `${layout.id} ${part}`);
		}
	});
}
