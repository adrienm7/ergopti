// tools/test/ci_readers/stress_plan.test.cjs

/**
 * ==============================================================================
 * MODULE: Stress Plan Tests
 * DESCRIPTION:
 * lib/stress-plan.cjs: one seed gives one run, whose rounds, groups and parts are written
 * down here, and a test red in every round is never mixed with an unstable one.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const Plan = require('../lib/stress-plan.cjs');

const FILES = ['a', 'b', 'c', 'd', 'e', 'f', 'g'];
const LAST_SEED = 2147483646;

test('a seed draws the numbers of the test runners', () => {
	// Each state is the one before times 16807, modulo 2^31 - 1.
	const draw = Plan.seeded(1);
	assert.deepEqual([draw(1e9), draw(1e10), draw(100)], [16807, 282475249, 73]);
	assert.equal(Plan.seeded(LAST_SEED)(1e10), 2147466840);
	for (const seed of [0, -1, LAST_SEED + 1, 1.5, '3', NaN])
		assert.throws(() => Plan.seeded(seed), {
			message: `A seed is a whole number from 1 to ${LAST_SEED}, not ${seed}.`
		});
});

test('a list is shuffled from its end, and left as it is', () => {
	const bounds = [];
	const first = (bound) => {
		bounds.push(bound);
		return 0;
	};
	const list = ['a', 'b', 'c', 'd'];
	assert.deepEqual(Plan.shuffled(list, first), ['b', 'c', 'd', 'a']);
	assert.deepEqual(bounds, [4, 3, 2]);
	assert.deepEqual(list, ['a', 'b', 'c', 'd']);
	assert.deepEqual(Plan.shuffled([], first), []);
});

test('every condition is dealt before one repeats, and none twice in a round', () => {
	const options = { seed: 5, rounds: 6, conditions: ['x', 'y', 'z'], perRound: 2 };
	const rounds = Plan.planRounds(options);
	assert.deepEqual(rounds, Plan.planRounds(options));
	assert.deepEqual(
		rounds.map(({ round }) => round),
		[1, 2, 3, 4, 5, 6]
	);
	for (const { conditions, seed } of rounds) {
		assert.equal(new Set(conditions).size, 2);
		assert.deepEqual(conditions, [...conditions].sort());
		assert.ok(seed >= 1 && seed <= LAST_SEED);
	}
	const dealt = (few) => Plan.planRounds({ ...options, perRound: 1, ...few });
	for (const seed of [1, 2, 3, 4]) {
		const names = dealt({ seed }).map(({ conditions }) => conditions[0]);
		assert.deepEqual(names.slice(0, 3).sort(), ['x', 'y', 'z']);
		assert.deepEqual(names.slice(3).sort(), ['x', 'y', 'z']);
	}
	assert.deepEqual(dealt({ perRound: 9 })[0].conditions, ['x', 'y', 'z']);
	assert.deepEqual(dealt({ conditions: [] })[5].conditions, []);
	assert.deepEqual(dealt({ rounds: 0 }), []);
});

test('the plan of a seed never changes: a round is replayed from it', () => {
	assert.deepEqual(
		Plan.planRounds({ seed: 5, rounds: 3, conditions: ['x', 'y', 'z'], perRound: 2 }),
		[
			{ round: 1, seed: 1670799425, conditions: ['x', 'y'] },
			{ round: 2, seed: 203572714, conditions: ['y', 'z'] },
			{ round: 3, seed: 505137721, conditions: ['x', 'z'] }
		]
	);
});

test('files are cut into groups that hold each of them once', () => {
	const groups = Plan.groupFiles(FILES, 3, 11);
	assert.deepEqual(
		groups.map((group) => group.length),
		[3, 3, 1]
	);
	assert.deepEqual(groups.flat(), Plan.shuffled(FILES, Plan.seeded(11)));
	assert.deepEqual(Plan.groupFiles(FILES, 7, 11).length, 1);
	assert.deepEqual(Plan.groupFiles([], 3, 11), []);
});

test('the parts of several machines share the files, and none runs empty', () => {
	const part = (index, count) => Plan.partOf(FILES, { index, count }, 11);
	const order = Plan.shuffled(FILES, Plan.seeded(11));
	assert.deepEqual(part(1, 3), [order[0], order[3], order[6]]);
	assert.deepEqual(part(2, 3), [order[1], order[4]]);
	assert.deepEqual(part(3, 3), [order[2], order[5]]);
	assert.deepEqual(part(7, 7), [order[6]]);
	assert.throws(() => part(8, 8), { message: 'Part 8/8 holds no file.' });
});

test('a unit is unstable when it gave two answers, failing when it gave one', () => {
	const round = (number, ran, red) => ({
		round: number,
		seed: number * 10,
		conditions: ['cpu'],
		ran,
		red: new Map(Object.entries(red))
	});
	const red = (number, detail) => ({
		round: number,
		seed: number * 10,
		conditions: ['cpu'],
		detail
	});
	const { unstable, failing } = Plan.judgeRounds([
		round(1, ['green', 'once', 'b', 'a', 'always', 'rare'], { always: 'd1', b: 'b1', a: 'a1' }),
		round(2, ['green', 'once', 'b', 'a', 'always', 'rare'], { always: 'd2', once: 'o2' }),
		round(3, ['green', 'once', 'rare'], { once: 'o3', rare: 'r3' })
	]);
	assert.deepEqual(unstable, [
		{ unit: 'once', rounds: 3, reds: [red(2, 'o2'), red(3, 'o3')] },
		{ unit: 'a', rounds: 2, reds: [red(1, 'a1')] },
		{ unit: 'b', rounds: 2, reds: [red(1, 'b1')] },
		{ unit: 'rare', rounds: 3, reds: [red(3, 'r3')] }
	]);
	assert.deepEqual(failing, [{ unit: 'always', rounds: 2, reds: [red(1, 'd1'), red(2, 'd2')] }]);
	assert.deepEqual(Plan.judgeRounds([]), { unstable: [], failing: [] });
});
