// tools/test/lib/ahk-fitness-cases.cjs

/**
 * ==============================================================================
 * MODULE: Tests Fit For A Batch, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the tests the AutoHotkey lane leaves
 * out of its batches: they are remembered for one state of their source, their
 * mutants still meet them, and only those they can kill run apart for them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { BatchJudge, paceOf } = require('../../mutation/ahk-batch.cjs');
const { Fitness } = require('../../mutation/ahk-fitness.cjs');
const { AhkLane } = require('../../mutation/ahk-lane.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');

const SOURCE = 'F(A) {\n\tif A\n\t\treturn 1\n\treturn 2\n}\n';
const named = (test, ms = 1) => ({ file: `s/${test}.ahk`, test, ms });

/** An empty cache and the state of the test files, as a lane hands them over. */
function keeper(kept = new Map()) {
	return {
		cache: { get: (key) => kept.get(key), set: (key, value) => kept.set(key, value) },
		hashes: { get: (file) => `state of ${file}` },
		killStates: (file) => `state of ${file}`
	};
}

/** What a batch judge of one copy needs, whose mutants all meet the tests given. */
const parts = (tests, suite = 's') => ({
	roots: ['copy'],
	suite,
	...keeper(),
	reaching: () => [tests, []],
	prove: async () => true,
	each: async (list, work) => {
		for (const item of list) await work(item, 0);
	}
});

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

/** Runs some work and gives the lines about one source it logged. */
async function logged(source, work) {
	const said = [];
	const { log } = console;
	// Other cases write to the log meanwhile.
	console.log = (line) => (line.includes(source) ? said.push(line) : log(line));
	try {
		await work();
	} finally {
		console.log = log;
	}
	return said;
}

/** The quick tests come first, nearest first, then the others by what they cost. */
function checkPace() {
	const tests = [
		named('pace_long', 9000),
		named('far', 5),
		named('slow', 900),
		named('pace', 40),
		named('slower', 2000)
	];
	const batches = new BatchJudge({ suite: 's', ...keeper(), reaching: () => [tests, []] });
	const mutant = { file: 'pace.ahk', source: SOURCE };
	assert.deepEqual(
		batches.sorted(mutant).map(({ test }) => test),
		['pace', 'far', 'slow', 'slower', 'pace_long']
	);
	assert.deepEqual([100, 101, 3000, 3001].map(paceOf), [1, 2, 2, 3]);
}

/** What is known of a test holds for one state of the source and of the test. */
async function checkMemory() {
	const kept = new Map();
	const { cache, hashes } = keeper(kept);
	const mutant = { file: 'memory.ahk', source: SOURCE };
	const once = named('once');
	const said = await logged('memory.ahk', () =>
		new Fitness(cache, hashes).note(mutant, once, 'second', 'said twice', true)
	);
	assert.deepEqual(said, [
		'  windows: woven memory.ahk: « once » (s/once.ahk) fails its second run: said twice'
	]);
	const known = (changed, states = hashes) =>
		new Fitness(cache, states).unfit({ ...mutant, ...changed }, once)?.why;
	assert.equal(known({}), 'said twice', 'the next run of the tool knows it');
	await logged('memory.ahk', () =>
		new Fitness(cache, hashes).note(mutant, named('late'), 'first', 'gone', false)
	);
	assert.equal(kept.size, 1, 'a fault an earlier mutant may have caused is not kept');
	assert.equal(known({ source: 'G() => 1\n' }), undefined, 'not of a changed source');
	assert.equal(known({ file: 'other.ahk' }), undefined, 'nor of another one');
	assert.equal(known({}, { get: () => 'changed' }), undefined, 'nor of a changed test');
}

/** A « once » test runs once, and only the mutants of the places it evaluates meet it again. */
async function checkOnce() {
	const [good, once, broken] = [named('good'), named('once'), named('broken')];
	const mutants = listMutants(SOURCE, 'ahk')
		.filter(({ operator, original }) => operator === 'number' && /^[12]$/.test(original))
		.filter(({ start }, index, list) => start !== list[index - 1]?.start)
		.map((mutant) => ({ ...mutant, source: SOURCE, file: 'fit.ahk' }));
	const lane = new AhkLane({
		quick: true,
		suite: 's',
		roots: ['copy'],
		...keeper(),
		sources: new Map([['fit.ahk', { functions: [], ids: [] }]]),
		coverage: { once: new Map() },
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	const { batches } = lane;
	let near = [good, once];
	lane.reaching = () => [near, []];
	const ran = [];
	batches.launch = async (_worker, _mutant, _text, listed, plan, learn) => {
		const names = listed.map(({ test, tries }) => `${test} ${tries}`);
		ran.push(`${plan.length}: ${names}`);
		const unusable = new Map();
		listed.forEach(({ test }, index) => {
			if (plan.length > 0 && test === 'once')
				unusable.set(index, { kind: 'second', why: 'again', early: true });
			if (test === 'broken') unusable.set(index, { kind: 'first', why: 'gone', early: true });
			if (test === 'good' && plan.length > 0) learn(index, '1-9');
		});
		return ended({
			states: new Map(plan.map(({ number }) => [number, 'survived'])),
			unusable,
			// It only reaches the first of the two values returned.
			places: plan.length === 0 ? [0, plan.length + 2] : null
		});
	};
	const judge = () =>
		batches.settle(
			mutants.map((mutant) => ({ mutant })),
			() => {},
			null
		);
	const apart = (mutant) =>
		lane.stages(mutant).stages.map((stage) => stage.map(({ test }) => test).join('+'));
	await logged('fit.ahk', judge);
	assert.deepEqual(ran, ['2: good 2,once 2', '0: once 1'], 'one run of its own for every mutant');
	assert.deepEqual(mutants.map(apart), [['good', 'once'], ['good']]);
	const [counted] = batches.fitness.summary().slice(1);
	assert.equal(counted, '    1 for « once » (s/once.ahk), once: again');

	near = [good, once, broken];
	const said = await logged('fit.ahk', judge);
	assert.deepEqual(ran.slice(2), ['2: good 0,broken 2'], 'nothing known is tried again');
	assert.equal(said.length, 1);
	assert.match(said[0], /« broken » .* fails its first run: gone/);
	assert.deepEqual(
		apart(mutants[1]),
		['good', 'broken'],
		'a test that says nothing meets them all'
	);
	lane.told.add(broken);
	assert.equal(lane.stages(mutants[1]).left, 1, 'one that fails alone too leaves them not judged');
	assert.deepEqual(apart(mutants[1]), ['good']);
}

/** A mutant out of time in a batch is settled there, as not judged, with what it did not meet. */
async function checkBudget() {
	const [quick, slow, beside] = [named('quick'), named('slow', 9000), named('beside')];
	const lane = new AhkLane({
		quick: true,
		budget: 5000,
		suite: 's',
		roots: ['copy'],
		...keeper(),
		sources: new Map([['fit.ahk', { functions: [], ids: [] }]]),
		coverage: { once: new Map() },
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	lane.reaching = () => [[quick, slow], [beside]];
	let runs = 0;
	lane.batches.launch = async (_worker, _mutant, _text, listed, plan) => {
		const state = listed.length > 1 ? 'capped' : 'survived';
		runs += 1;
		// Its time goes on trying the tests, until they are known.
		const cap = { left: 1, tried: runs === 2 ? 5000 : 0 };
		return ended({
			states: new Map(plan.map(({ number }) => [number, state])),
			capped: new Map(state === 'capped' ? plan.map(({ number }) => [number, cap]) : [])
		});
	};
	const [mutant] = listMutants(SOURCE, 'ahk');
	const told = [];
	await lane.settle(
		[{ mutant: { ...mutant, source: SOURCE, file: 'budget.ahk' } }],
		(_job, state, left) => told.push(`${state} ${left}`),
		null
	);
	assert.equal(runs, 3, 'judged again, once, after it spent its time on tries');
	assert.deepEqual(told, ['not judged 2'], 'the slow test, and the one that only loads beside');
}

/** Runs every case. */
async function checkFitness() {
	checkPace();
	await checkMemory();
	await checkOnce();
	await checkBudget();
}

module.exports = { checkFitness, ended, keeper, parts };
