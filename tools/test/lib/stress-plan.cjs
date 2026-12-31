// tools/test/lib/stress-plan.cjs

/**
 * ==============================================================================
 * MODULE: Stress Plan
 * DESCRIPTION:
 * Decides, from one seed, the order, the grouping and the host conditions of
 * each round of the stress run, and tells which tests gave two answers.
 *
 * FEATURES & RATIONALE:
 * 1. One seed describes a whole run: the same seed replays the round that
 *    turned a test red.
 * 2. A test that is red in every round is a plain failure; a test that is red
 *    in some rounds only is unstable. The two are never mixed.
 * ==============================================================================
 */

'use strict';

// The generator the test runners use for --shuffle, so a seed means one thing.
const MULTIPLIER = 16807;
const MODULUS = 2147483647;

/**
 * A repeatable source of whole numbers.
 * @param {number} seed From 1 to 2147483646.
 * @returns {(bound: number) => number} Draws a number from 0 to bound - 1.
 */
function seeded(seed) {
	if (!Number.isSafeInteger(seed) || seed < 1 || seed >= MODULUS)
		throw new Error(`A seed is a whole number from 1 to ${MODULUS - 1}, not ${seed}.`);
	let state = seed;
	return (bound) => {
		state = (state * MULTIPLIER) % MODULUS;
		return state % bound;
	};
}

/**
 * Orders a list by a random source.
 * @template T
 * @param {T[]} list Left as it is.
 * @param {(bound: number) => number} draw seeded().
 * @returns {T[]}
 */
function shuffled(list, draw) {
	const result = [...list];
	for (let index = result.length - 1; index > 0; index--) {
		const other = draw(index + 1);
		[result[index], result[other]] = [result[other], result[index]];
	}
	return result;
}

/**
 * Plans every round of a run.
 * @param {{seed: number, rounds: number, conditions: string[], perRound: number}} options
 *   perRound is how many conditions a round combines.
 * @returns {{round: number, seed: number, conditions: string[]}[]}
 */
function planRounds({ seed, rounds, conditions, perRound }) {
	const draw = seeded(seed);
	// Named twice, a condition would be waited for in a round that already holds it.
	const names = [...new Set(conditions)];
	let deck = [];
	return Array.from({ length: rounds }, (_, index) => {
		const chosen = [];
		while (chosen.length < Math.min(perRound, names.length)) {
			// Dealt from a deck, so every condition appears before one repeats.
			if (deck.length === 0) deck = shuffled(names, draw);
			const next = deck.shift();
			if (!chosen.includes(next)) chosen.push(next);
		}
		return { round: index + 1, seed: draw(MODULUS - 1) + 1, conditions: chosen.sort() };
	});
}

/**
 * Cuts shuffled files into groups that share a process.
 * @param {string[]} files Test files.
 * @param {number} size Files of one process.
 * @param {number} seed The round's seed.
 * @returns {string[][]}
 */
function groupFiles(files, size, seed) {
	const order = shuffled(files, seeded(seed));
	const groups = [];
	for (let index = 0; index < order.length; index += size)
		groups.push(order.slice(index, index + size));
	return groups;
}

/**
 * The files one machine of several runs. The parts of one seed share no file and
 * together hold them all; a file stays in its part in every round, so that its
 * answers can be compared.
 * @param {string[]} files Test files.
 * @param {{index: number, count: number}} part Which part, from 1, of how many.
 * @param {number} seed The run's seed, which is not a round's.
 * @returns {string[]}
 */
function partOf(files, { index, count }, seed) {
	const chosen = shuffled(files, seeded(seed)).filter((_, at) => at % count === index - 1);
	if (chosen.length === 0) throw new Error(`Part ${index}/${count} holds no file.`);
	return chosen;
}

/**
 * Sorts the outcomes of every round.
 * @param {{round: number, seed: number, conditions: string[], ran: string[], red: Map<string, string>}[]} rounds
 *   ran names every unit that gave an answer, red maps a red unit to its detail.
 * @returns {{unstable: object[], failing: object[]}} Each entry names the unit,
 *   its red and total rounds, and one replayable red round.
 */
function judgeRounds(rounds) {
	const seen = new Map();
	for (const round of rounds)
		for (const unit of round.ran) {
			const entry = seen.get(unit) || { unit, rounds: 0, reds: [] };
			entry.rounds += 1;
			if (round.red.has(unit))
				entry.reds.push({
					round: round.round,
					seed: round.seed,
					conditions: round.conditions,
					detail: round.red.get(unit)
				});
			seen.set(unit, entry);
		}
	const reds = [...seen.values()]
		.filter((entry) => entry.reds.length > 0)
		.sort(
			(a, b) => b.reds.length / b.rounds - a.reds.length / a.rounds || (a.unit < b.unit ? -1 : 1)
		);
	return {
		unstable: reds.filter((entry) => entry.reds.length < entry.rounds),
		failing: reds.filter((entry) => entry.reds.length === entry.rounds)
	};
}

/** Characters a report line keeps of each end of a failure. */
const KEPT_END = 150;

/**
 * A failure on one line, its middle left out: a program says what failed at the
 * start and, in a traceback, why at the end.
 * @param {string} detail
 * @returns {string}
 */
function shortened(detail) {
	const line = detail.replace(/\s+/g, ' ').trim();
	return line.length <= 2 * KEPT_END
		? line
		: `${line.slice(0, KEPT_END)} … ${line.slice(-KEPT_END)}`;
}

module.exports = { groupFiles, judgeRounds, partOf, planRounds, seeded, shortened, shuffled };
