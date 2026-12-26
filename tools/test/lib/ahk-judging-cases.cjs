// tools/test/lib/ahk-judging-cases.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Mutation Verdict Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the verdicts of the AutoHotkey lane:
 * which ones a batch gives, and that a mutant only survives once every test that
 * can kill it judged it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	BatchJudge,
	judging,
	limitAfter,
	openMutants,
	readSteps,
	refusedLine
} = require('../../mutation/ahk-batch.cjs');
const { AhkLane, stagesOf } = require('../../mutation/ahk-lane.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');

/** Which verdicts of a batch are kept, and how long one mutant may take. */
function checkBatches() {
	assert.deepEqual(
		readSteps(
			'ready\nunusable\t2\tfirst run: gone\n4\tstarted\n4\tkilled\n5\tstarted\n5\tsurvived\n6\tstarted\n'
		),
		{
			states: new Map([
				[4, 'killed'],
				[5, 'survived']
			]),
			stopped: 6,
			ready: true,
			trying: null,
			absent: false,
			unusable: new Map([[1, 'first run: gone']])
		}
	);
	assert.equal(readSteps('7\tstarted\n7\tdamaged\n').stopped, 7, 'damaged memory settles nothing');
	assert.equal(refusedLine('Z:\\a.ahk (41) : ==> Missing operand.'), 41);
	assert.equal(refusedLine('ready'), null);
	const after = (result) =>
		openMutants(
			{ woven: [0, 1, 2, 3, 5], owners: [undefined, [1, 2, 3]] },
			{ states: new Map(), stopped: null, refusedLine: null, output: '', ...result }
		);
	assert.deepEqual(
		after({ states: new Map([[1, 'killed']]), stopped: 3 }),
		[[1, 3, 5]],
		'the mutant that ended the process is left out'
	);
	assert.deepEqual(after(readSteps('absent\n')), [], 'a file only a child script loads');
	assert.deepEqual(
		after({ refusedLine: 2 }),
		[[0, 5], [1, 2], [3]],
		'the refused line is searched'
	);
	assert.deepEqual(
		after({ refusedLine: 1 }),
		[[], [0, 1, 2], [3, 5]],
		'a refused line no mutant is known for condemns none of them'
	);
	assert.deepEqual(openMutants({ woven: [4], owners: [] }, { refusedLine: 1 }), [[]]);
	checkPatience();
	assert.match(judging('A()\nRunTests()\n'), /^A\(\)\nMutationJudge\(\)\n/);
	assert.throws(() => judging('A()'), /RunTests/);

	const shape = (tests) => stagesOf(tests).map((stage) => stage.map(({ test }) => test).join());
	const timed = (...times) => times.map((ms, index) => ({ test: `t${index}`, ms }));
	assert.deepEqual(shape(timed(900, 5, 400)), ['t1,t2', 't0'], 'the quickest tests judge first');
	assert.deepEqual(shape(timed(5000)), ['t0'], 'a slow test alone still judges');
	assert.deepEqual(
		shape(timed(10, 29000, 20000)),
		['t0', 't2', 't1'],
		'the slowest tests come last, and none is left out'
	);
	assert.deepEqual(shape([]), []);
}

/** How long a script may stay silent, and what a test that never ends leaves. */
function checkPatience() {
	const tests = [{ ms: 10 }, { ms: 90000 }];
	const after = (steps) => limitAfter(readSteps(steps), tests, 7);
	assert.equal(after(''), 120000, 'the script loads');
	assert.equal(after('trying\t1\n'), 120060);
	assert.equal(after('trying\t1\ntrying\t2\n'), 660000, 'a slow test has its own time, twice');
	assert.equal(after('trying\t1\ntrying\t2\nready\n1\tstarted\n'), 7, 'then each mutant');
	const blocked = readSteps('trying\t1\ntrying\t2\n');
	assert.equal(blocked.trying, 1);
	assert.deepEqual(
		openMutants({ woven: [0, 2, 3], owners: [] }, { ...blocked, refusedLine: null, output: '' }),
		[[0, 2, 3]],
		'a test that never ends condemns no mutant and halves nothing'
	);
}

/** A test that never ends is left out by its name, and the batch runs again whole, once. */
async function checkBlockedTest() {
	const source = 'F() {\n\treturn 1 + 2\n}\n';
	const mutants = listMutants(source, 'ahk')
		.slice(0, 3)
		.map((mutant) => ({ ...mutant, source, file: 'f.ahk' }));
	const tests = ['good', 'blocked'].map((test) => ({ file: `s/${test}.ahk`, test, ms: 1 }));
	const batches = new BatchJudge({
		roots: ['copy'],
		suite: 's',
		reaching: () => [tests, []],
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	const ran = [];
	const run = async (_worker, jobs, choose, { woven }) => {
		const left = batches.withoutAside('f.ahk', choose(jobs[0].mutant));
		ran.push(`${jobs.length}: ${left.map(({ test }) => test)}`);
		const trying = left.length > 1 ? 1 : null;
		if (trying !== null)
			batches.setAside('f.ahk', { file: 'blocked.ahk', test: 'blocked' }, 'never ends');
		const states = trying === null ? woven.map((index) => [index + 1, 'survived']) : [];
		const spared = new Set(trying === null ? woven.map((index) => index + 1) : []);
		return {
			states: new Map(states),
			stopped: null,
			trying,
			refusedLine: null,
			output: '',
			spared
		};
	};
	batches.run = run;
	const told = [];
	const said = [];
	const { log } = console;
	// Other cases write to the log meanwhile.
	console.log = (line) => (line.includes('f.ahk') ? said.push(line) : log(line));
	try {
		await batches.round(
			mutants.map((mutant) => ({ mutant })),
			(mutant) => batches.sorted(mutant),
			(_job, state) => told.push(state),
			null
		);
	} finally {
		console.log = log;
	}
	assert.deepEqual(ran, ['3: good,blocked', '3: good'], 'the batch is not halved');
	assert.deepEqual(told, ['survived', 'survived', 'survived']);
	assert.equal(batches.met.size, 0, 'the test left out still has to judge them');
	assert.equal(said.length, 1, said.join());
	assert.match(said[0], /« blocked » \(blocked\.ahk\) never ends/);
}

/** A batch gives a mutant that lives every test entering its code before letting it go. */
async function checkRounds() {
	const source = 'F() {\n\treturn 1 + 2\n}\n';
	const mutants = listMutants(source, 'ahk')
		.slice(0, 3)
		.map((mutant) => ({ ...mutant, source, file: 'f.ahk' }));
	const tests = [
		{ file: 'quick.ahk', test: 'quick', ms: 10 },
		{ file: 'slow.ahk', test: 'slow', ms: 90000 }
	];
	const batches = new BatchJudge({
		roots: ['copy'],
		suite: '',
		reaching: () => [tests, []],
		each: async (list, work) => {
			for (const item of list) await work(item, 0);
		}
	});
	const ran = [];
	batches.run = async (_worker, jobs, choose) => {
		const names = choose(jobs[0].mutant).map(({ test }) => test);
		ran.push(`${jobs.length}: ${names}`);
		const verdict = (job) =>
			job.mutant === mutants[0] && names.includes('slow') ? 'killed' : 'survived';
		return {
			states: new Map(jobs.map((job, index) => [index + 1, verdict(job)])),
			stopped: null,
			trying: null,
			refusedLine: null,
			output: '',
			// The last one met a test that fails without any mutant.
			spared: new Set(names.includes('slow') ? [3] : [])
		};
	};
	const told = [];
	await batches.settle(
		mutants.map((mutant) => ({ mutant })),
		({ mutant }, state) => told.push(`${mutants.indexOf(mutant)} ${state}`),
		null
	);
	assert.deepEqual(ran, ['3: quick', '3: quick,slow']);
	assert.deepEqual(told, ['0 killed', '1 survived', '2 survived']);
	assert.deepEqual([...batches.met], [mutants[1]], 'one a failing test left out is judged again');
	const said = [];
	const { log } = console;
	console.log = (line) => said.push(line);
	try {
		const plan = [
			{ number: 4, tests: [0] },
			{ number: 5, tests: [0, 1] }
		];
		assert.deepEqual(
			[...batches.spared(new Map([[1, 'second run: old']]), tests, plan, 'f.ahk')],
			[5]
		);
	} finally {
		console.log = log;
	}
	assert.equal(said.length, 1);
	assert.match(
		said[0],
		/f\.ahk: « slow » \(slow\.ahk\) fails \(second run: old\) without any mutant/
	);
	assert.deepEqual(
		batches.withoutAside('f.ahk', tests),
		[tests[0]],
		'the next batches of that source leave it out, so it is named once'
	);
	assert.deepEqual(batches.withoutAside('g.ahk', tests), tests, 'those of another do not');
}

/** A mutant judged alone survives only the tests that all judged it. */
async function checkAlone() {
	const test = (name, ms = 1) => ({ file: `${name}.ahk`, test: name, ms });
	const [near, slow, beside] = [test('near'), test('slow', 90000), test('beside')];
	const verdict = async ({ quick = false, met = false, fails = [], kills = null }) => {
		const lane = new AhkLane({ quick, suite: '' });
		const mutant = {
			file: 'f.ahk',
			source: 'A := 1',
			start: 5,
			end: 6,
			replacement: '2',
			paths: []
		};
		const stages = [];
		lane.reaching = () => [[near, slow], [beside]];
		lane.batches.reaching = lane.reaching;
		if (met) lane.batches.met.add(mutant);
		lane.tree = { write() {}, mend: () => [] };
		lane.tell = () => {};
		// A test named twice in fails also fails apart.
		lane.baseline = async (_worker, stage) => {
			const failing = (name) =>
				fails.filter((other) => other === name).length > (stage.length > 1 ? 0 : 1);
			return {
				names: new Set(stage.map(({ test: name }) => name).filter((name) => !failing(name)))
			};
		};
		lane.judgeStage = async (_worker, stage, { names }) => {
			stages.push([...names].join('+'));
			return names.has(kills) ? 'killed' : 'survived';
		};
		const { state, left } = await lane.judgeMutant(0, mutant, []);
		return `${state}${left ? ` ${left}` : ''}: ${stages}`;
	};
	assert.equal(await verdict({}), 'survived: near,slow,beside', 'every test runs');
	assert.equal(await verdict({ kills: 'slow' }), 'killed: near,slow', 'the slowest one can kill');
	assert.equal(await verdict({ quick: true }), 'not judged 1: near,slow');
	assert.equal(await verdict({ quick: true, met: true }), 'not judged 1: near');
	assert.equal(await verdict({ fails: ['slow', 'slow'] }), 'not judged 1: near,beside');
	const pair = new AhkLane({ quick: false, suite: '' });
	pair.reaching = () => [[near, beside], []];
	pair.tree = { write() {}, mend: () => [] };
	const runs = [];
	pair.baseline = async (_worker, stage) => ({
		names: new Set(stage.length > 1 ? ['near'] : stage.map(({ test: name }) => name))
	});
	pair.judgeStage = async (_worker, _stage, { names }) => (
		runs.push([...names].join('+')),
		'survived'
	);
	const alone = { file: 'f.ahk', source: 'A := 1', start: 5, end: 6, replacement: '2', paths: [] };
	assert.equal((await pair.judgeMutant(0, alone, [])).state, 'survived');
	assert.deepEqual(runs, ['near', 'beside'], 'one that fails beside another judges apart');
	pair.baseline = async (_worker, stage) => ({
		names: new Set(stage.length > 1 ? [] : stage.map(({ test: name }) => name))
	});
	assert.equal((await pair.judgeMutant(0, alone, [])).state, 'survived');
	assert.deepEqual(runs.slice(2), ['near', 'beside'], 'a group that fails whole is split');
}

/** Runs every case. */
async function checkVerdicts() {
	checkBatches();
	await checkRounds();
	await checkBlockedTest();
	await checkAlone();
}

module.exports = { checkVerdicts };
