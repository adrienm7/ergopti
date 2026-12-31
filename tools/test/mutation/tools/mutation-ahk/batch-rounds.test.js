// tools/test/mutation/tools/mutation-ahk/batch-rounds.test.js

/**
 * ==============================================================================
 * MODULE: Which Process Judges Which Mutant
 * DESCRIPTION:
 * The rounds of the batches: the tests a mutant meets first, when it is judged
 * again, what one process teaches the next, and when they stop.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { BatchJudge } from '../../../../mutation/ahk-batch.cjs';
import { listMutants } from '../../../../mutation/mutants.cjs';
import { withClock } from './lib/fake-wine.js';
import { saying } from './lib/said.js';

const SOURCE = 'F(A) {\n\tif A\n\t\treturn 1\n\treturn 2\n}\n';
const MUTANTS = listMutants(SOURCE, 'ahk').map((mutant) => ({
	...mutant,
	source: SOURCE,
	file: 'f.ahk'
}));
const jobsOf = (count) => MUTANTS.slice(0, count).map((mutant) => ({ mutant }));
const named = (test, ms = 1) => ({ file: `s/${test}.ahk`, test, ms });

/** What a process that ends by itself gives, but for what a case changes. */
const ended = (changed) => ({
	states: new Map(),
	killers: new Map(),
	capped: new Map(),
	stopped: null,
	ready: true,
	trying: null,
	suspect: null,
	unusable: new Map(),
	refusedLine: null,
	output: '',
	...changed
});
const all = (plan, state) => new Map(plan.map(({ number }) => [number, state]));

/** A judge whose processes answer in turn, and the plans they were given. */
function judge(tests, answers, { budget = 0, prove = async () => true, workers = 1 } = {}) {
	const cache = new Map();
	const batches = new BatchJudge({
		roots: Array(workers).fill('copy'),
		suite: 's',
		budget,
		prove,
		cache,
		hashes: new Map(),
		killStates: () => 'state',
		reaching: () => [tests, []],
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	const plans = [];
	batches.launch = async (_worker, _mutant, _text, listed, plan, learn) => {
		plans.push({ tests: listed.map(({ test: name, tries }) => `${name} ${tries}`), plan });
		listed.forEach((_, index) => learn(index, 'any'));
		const answer = answers.length > 1 ? answers.shift() : answers[0];
		return ended(answer(plan));
	};
	return { batches, plans, cache };
}

/** The tests of each process, and what was recorded of each mutant. */
async function settled(judging, count = 1, deadline = null) {
	const told = [];
	const jobs = jobsOf(count);
	const record = (job, state, left) =>
		told.push(`${jobs.indexOf(job)} ${state}${left === undefined ? '' : ` ${left}`}`);
	const { lines } = await saying(() => judging.batches.settle(jobs, record, deadline));
	return { runs: judging.plans.map(({ tests }) => tests.join()), told, lines };
}

test('a mutant killed by its likeliest tests meets no other process', async () => {
	const tests = [named('quick'), named('long', 9000)];
	const killed = judge(tests, [
		(plan) => ({
			states: all(plan, 'killed'),
			killers: new Map([[1, { index: 0, by: 'test' }]])
		})
	]);
	assert.deepEqual(await settled(killed), { runs: ['quick 2'], told: ['0 killed'], lines: [] });
});

test('a mutant out of time is judged again only when tries took some of it', async () => {
	const tests = [named('quick'), named('long', 9000)];
	const survived = (plan) => ({ states: all(plan, 'survived') });
	const capped = (tried) => (plan) => ({
		states: all(plan, 'capped'),
		capped: new Map([[1, { left: 1, tried }]])
	});
	const over = async (tried) => settled(judge(tests, [survived, capped(tried), capped(0)]));
	assert.deepEqual((await over(0)).runs.length, 2);
	const again = await over(1);
	assert.deepEqual([again.runs.length, again.told], [3, ['0 capped 1']]);
});

test('no process opens for a mutant no test enters', async () => {
	const none = judge([], [(plan) => ({ states: all(plan, 'survived') })]);
	assert.deepEqual(await settled(none), { runs: [], told: [], lines: [] });
});

test('without a budget the runs of a known test fill a process', async () => {
	const tests = Array.from({ length: 30 }, (_, index) => named(`t${index}`, 500));
	const run = async (budget) => {
		const known = judge(tests, [(plan) => ({ states: all(plan, 'survived') })], { budget });
		tests.forEach((test) => known.batches.fitness.learn(MUTANTS[0], test, 'any'));
		const jobs = Array.from({ length: 21 }, () => jobsOf(1)[0]);
		await known.batches.round(
			jobs,
			() => tests,
			() => {},
			null
		);
		return known.plans.map(({ plan }) => plan.length);
	};
	assert.deepEqual(await run(0), [20, 1], 'fifteen seconds each, five minutes for a process');
	assert.deepEqual(await run(1000), [21]);
});

test('a mutant whose tests take long is left to its own process at once', async () => {
	const runs = async (tests, options) => {
		const slow = judge(tests, [(plan) => ({ states: all(plan, 'survived') })], options);
		const { runs: seen, told } = await settled(slow, 2);
		return [seen.length, told];
	};
	const far = named('far', 14000);
	assert.deepEqual(await runs([named('one', 15001)]), [0, []], 'a single test can be too long');
	// The quick tests judge both, and the long ones of the survivors wait for no batch.
	assert.deepEqual(await runs([named('quick', 1), far, named('further', 1000)]), [1, []]);
	assert.equal((await runs([named('quick', 1), far, named('further', 999)]))[0], 2);
	// A mutant pays no more than its budget.
	assert.equal((await runs([named('one', 15001)], { budget: 15000 }))[0], 1);
	assert.equal((await runs([named('one', 15002)], { budget: 15001 }))[0], 0);
});

test('no process opens after the deadline', () =>
	withClock(async (clock) => {
		const run = async (deadline) => {
			const alive = judge([named('quick')], [(plan) => ({ states: all(plan, 'survived') })]);
			return (await settled(alive, 1, deadline)).runs.length;
		};
		assert.equal(await run(clock.ms), 1, 'its last moment is still in time');
		assert.equal(await run(clock.ms - 1), 0);
		assert.equal(await run(clock.ms + 1), 1);
	}));

test('a test costs its tries once, and its run for each mutant once it is known', () => {
	const [quick] = [named('quick', 40)];
	const { batches } = judge([quick], []);
	const price = () => batches.price(MUTANTS[0], quick);
	assert.deepEqual(price(), { trial: 80, run: 0 }, 'nobody knows which it can kill');
	batches.fitness.learn(MUTANTS[0], quick, 'any');
	assert.deepEqual(price(), { trial: 0, run: 40 });
	batches.fitness.suspect(MUTANTS[0], quick);
	assert.deepEqual(price(), { trial: 40, run: 40 });
});

test('no test is lost between the quick ones and the others', () => {
	const tests = [named('slow', 101), named('edge', 100), named('quick', 99)];
	const { batches } = judge(tests, []);
	const names = batches.sorted(MUTANTS[0]).map(({ test: name }) => name);
	assert.deepEqual(names.sort(), ['edge', 'quick', 'slow']);
	assert.equal(batches.sorted(MUTANTS[0]).at(-1).test, 'slow');
});

test('the likeliest tests are those that fit two seconds, or the first alone', () => {
	const { batches } = judge([], []);
	const chosen = (...times) =>
		batches
			.likeliest(
				MUTANTS[0],
				times.map((ms) => ({ ms }))
			)
			.map(({ ms }) => ms);
	assert.deepEqual(chosen(1500, 500), [1500, 500]);
	assert.deepEqual(chosen(1500, 501, 400), [1500, 400], 'a longer one leaves its place');
	assert.deepEqual(chosen(2001, 2002), [2001]);
	assert.deepEqual(chosen(2001, 500), [500]);
	assert.deepEqual(chosen(), []);
});

test('each mutant is given the numbers its tests have in the list', async () => {
	const tests = [named('one'), named('two')];
	const { batches, plans } = judge(tests, [(plan) => ({ states: all(plan, 'survived') })]);
	const jobs = jobsOf(3);
	const choose = (mutant) => (mutant === MUTANTS[2] ? [tests[1]] : tests);
	await batches.round(jobs, choose, () => {}, null);
	assert.deepEqual(plans[0].plan.map((mutant) => mutant.tests).sort(), [[0, 1], [0, 1], [1]]);
});

test('the mutant a process ended on is left out, the others are judged', async () => {
	const { batches, plans } = judge(
		[named('one')],
		[
			(plan) => ({ stopped: plan[0].number, states: new Map() }),
			(plan) => ({ states: all(plan, 'survived') })
		]
	);
	await batches.round(
		jobsOf(2),
		() => [named('one')],
		() => {},
		null
	);
	assert.deepEqual(
		plans.map(({ plan }) => plan.length),
		[2, 1]
	);
	const alone = judge([named('one')], [(plan) => ({ stopped: plan[0].number })]);
	await alone.batches.round(
		jobsOf(1),
		() => [named('one')],
		() => {},
		null
	);
	assert.equal(alone.plans.length, 1, 'nothing is left to judge');
});

test('a test that failed without its mutant is tried before the next one', async () => {
	const tests = [named('one')];
	const { batches, plans } = judge(tests, [
		(plan) => ({ states: all(plan, 'survived') }),
		() => ({ suspect: 0 }),
		(plan) => ({ states: all(plan, 'survived') })
	]);
	const round = () =>
		batches.round(
			jobsOf(1),
			() => tests,
			() => {},
			null
		);
	await round();
	await round();
	assert.deepEqual(
		plans.map(({ tests: list }) => list.join()),
		['one 2', 'one 0', 'one 1']
	);
});

test('a test that never ends is only remembered when no mutant ran before it', async () => {
	const fault = async (states) => {
		const tests = [named('one')];
		const { batches, cache } = judge(tests, [
			(plan) => ({ trying: 0, states: states ? all(plan, 'survived') : new Map() }),
			(plan) => ({ states: all(plan, 'survived') })
		]);
		const { lines } = await saying(() =>
			batches.round(
				jobsOf(1),
				() => batches.sorted(MUTANTS[0]),
				() => {},
				null
			)
		);
		assert.deepEqual(lines, [
			'  windows: woven f.ahk: « one » (s/one.ahk) never ends without any mutant'
		]);
		assert.deepEqual(batches.fitness.unfit(MUTANTS[0], tests[0]).why, '');
		return [...cache.keys()].filter((key) => key.startsWith('unfit:')).length;
	};
	assert.equal(await fault(false), 1);
	assert.equal(await fault(true), 0);
});

test('two processes in a row ended on their first mutant doubt their tests', () => {
	const { batches } = judge([], []);
	const stuck = (stopped, judged = 0) =>
		batches.isStuck({ file: 'f.ahk' }, { stopped, states: { size: judged } });
	assert.deepEqual([stuck(1), stuck(1)], [false, true]);
	assert.deepEqual([stuck(1), stuck(null), stuck(1)], [false, false, false], 'not in a row');
	assert.deepEqual([stuck(1), stuck(4, 2)], [true, false], 'it judged some before');
	assert.deepEqual([stuck(null), stuck(null)], [false, false]);
});

test('a kill counts once its test fails with the mutant alone', async () => {
	const tests = [named('quick'), named('other', 2)];
	const kills = (plan) => ({
		states: all(plan, 'killed'),
		killers: new Map(plan.map(({ number }) => [number, { index: 1, by: 'test' }]))
	});
	const asked = [];
	const prove = async (worker, mutant, { test: name, ms }) => {
		asked.push([worker, MUTANTS.indexOf(mutant), name, ms]);
		return mutant !== MUTANTS[1];
	};
	const { runs, told } = await settled(judge(tests, [kills], { prove }), 3);
	assert.deepEqual(asked, [
		[0, 0, 'other', 2],
		[0, 1, 'other', 2],
		[0, 2, 'other', 2]
	]);
	// Nothing is said of the second one, and its own process judges it.
	assert.deepEqual([runs.length, told], [1, ['0 killed', '2 killed']]);
});

test('the kills of some processes are proved before the next ones start', async () => {
	const steps = [];
	const kills = (plan) => {
		steps.push('batch');
		return {
			states: all(plan, 'killed'),
			killers: new Map(plan.map(({ number }) => [number, { index: 0, by: 'test' }]))
		};
	};
	const prove = async () => steps.push('proof');
	const long = judge([named('long', 14000)], [kills], { prove, workers: 2 });
	long.batches.fitness.learn(MUTANTS[0], named('long', 14000), 'any');
	// Five minutes for a process: 21 runs of that test.
	const jobs = Array.from({ length: 21 * 9 }, () => jobsOf(1)[0]);
	await long.batches.round(
		jobs,
		() => [named('long', 14000)],
		() => {},
		null
	);
	assert.deepEqual(
		steps
			.join()
			.match(/(?:batch,?)+/g)
			.map((some) => some.match(/batch/g).length),
		[8, 1],
		'four for each worker'
	);
});

test('a kill waits for its proof when the time of the run is over', async () => {
	await withClock(async (clock) => {
		const kills = (plan) => {
			clock.ms += 2;
			return { states: all(plan, 'killed'), killers: new Map([[1, { index: 0, by: 'test' }]]) };
		};
		const prove = () => assert.fail('no process starts any more');
		const late = judge([named('quick')], [kills], { prove });
		assert.deepEqual((await settled(late, 1, Date.now() + 1)).told, []);
	});
});
