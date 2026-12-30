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
const { BatchJudge, limitAfter } = require('../../mutation/ahk-batch.cjs');
const { openMutants, readSteps, refusedLine } = require('../../mutation/ahk-steps.cjs');
const { judging } = require('../../mutation/ahk-judge.cjs');
const { checkComposing } = require('./ahk-composing-cases.cjs');
const { checkKeptCoverage } = require('./ahk-kept-coverage-cases.cjs');
const { checkKillStates } = require('./ahk-kill-state-cases.cjs');
const { checkModuleTests } = require('./ahk-module-tests-cases.cjs');
const { checkFitness, ended, keeper, parts } = require('./ahk-fitness-cases.cjs');
const { AhkLane, capStages, stagesOf } = require('../../mutation/ahk-lane.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');

/** Which verdicts of a batch are kept, and how long one mutant may take. */
function checkBatches() {
	assert.deepEqual(
		readSteps(
			'ready\ntrying\t1\ntried\t1\t3-5\ntrying\t2\nunusable\t2\tfirst\tgone\n4\tstarted\n4\tkilled\t1\ttest\n5\tstarted\n5\tsurvived\n6\tstarted\n'
		),
		{
			states: new Map([
				[4, 'killed'],
				[5, 'survived']
			]),
			killers: new Map([[4, { index: 0, by: 'test' }]]),
			capped: new Map(),
			stopped: 6,
			ready: true,
			trying: null,
			absent: false,
			unusable: new Map([[1, { kind: 'first', why: 'gone', early: true }]]),
			running: null,
			suspect: null,
			tried: new Map([[0, '3-5']]),
			places: null
		}
	);
	assert.deepEqual(
		readSteps('ready\n4\tstarted\n4\tcapped\t31\t250\n').capped,
		new Map([[4, { left: 31, tried: 250 }]]),
		'one out of time is settled, with the tests it did not meet'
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
	assert.match(judging('A()\nRunTests()\n', 'MutationProbe'), /^A\(\)\nMutationProbe\(\)\n/);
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
	const paid = (stages, budget) => {
		const { stages: kept, left } = capStages(stages, budget);
		return `${kept.map((stage) => stage.map(({ test }) => test).join()).join(' ')} ${left}`;
	};
	const stages = [timed(10, 400), timed(700, 5000)];
	assert.equal(paid(stages, 0), 't0,t1 t0,t1 0', 'without a budget every test runs');
	assert.equal(paid(stages, 1200), 't0,t1 t0 1');
	assert.equal(paid([timed(9000), timed(1)], 1200), 't0 1', 'the first test always runs');
}

/** How long a script may stay silent, and what a test that never ends leaves. */
function checkPatience() {
	const tests = [{ ms: 10 }, { ms: 90000 }];
	const after = (steps) => limitAfter(readSteps(steps), tests);
	assert.equal(after(''), 120000, 'the script loads');
	assert.equal(after('ready\n1\tstarted\ntrying\t1\n'), 120060, 'a test has its own time');
	assert.equal(after('ready\n1\tstarted\ntrying\t2\n'), 660000, 'a slow one too');
	assert.equal(after('ready\n1\tstarted\n'), 5120, 'the quick tests have theirs together');
	assert.equal(after('ready\n1\tstarted\n1\trunning\t2\n'), 1085000, 'each slow one has its own');
	assert.equal(after('ready\n1\trunning\t2\n1\tkilled\n'), 5120);
	const late = readSteps('ready\n1\tkilled\ntrying\t2\nunusable\t2\tfirst\tgone\n');
	assert.equal(late.unusable.get(1).early, false, 'an earlier mutant may be the cause');
	const blocked = readSteps('ready\n1\tstarted\n1\tkilled\n3\tstarted\ntrying\t2\n');
	assert.equal(blocked.trying, 1);
	assert.deepEqual(
		openMutants({ woven: [0, 2, 3], owners: [] }, { ...blocked, refusedLine: null, output: '' }),
		[[2, 3]],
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
	const batches = new BatchJudge(parts(tests));
	const ran = [];
	batches.launch = async (_worker, _mutant, _text, listed, plan, learn) => {
		ran.push(`${plan.length}: ${listed.map(({ test, tries }) => `${test} ${tries}`)}`);
		const trying = listed.length > 1 ? 1 : null;
		if (trying === null) learn(0, '1-9');
		return ended({
			states: new Map(trying === null ? plan.map(({ number }) => [number, 'survived']) : []),
			ready: trying === null,
			trying
		});
	};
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
	assert.deepEqual(ran, ['3: good 2,blocked 2', '3: good 2'], 'the batch is not halved');
	assert.deepEqual(told, ['survived', 'survived', 'survived']);
	assert.deepEqual(
		batches.doubts(mutants[0]).map(({ test }) => test),
		['blocked'],
		'the test left out still has to judge them'
	);
	assert.equal(said.length, 1, said.join());
	assert.match(said[0], /« blocked » \(s\/blocked\.ahk\) never ends/);
}

/** A batch gives a mutant that lives every test entering its code before letting it go. */
async function checkRounds() {
	const source = 'F() {\n\treturn 1 + 2\n}\n';
	const mutants = listMutants(source, 'ahk')
		.slice(0, 3)
		.map((mutant) => ({ ...mutant, source, file: 'f.ahk' }));
	const tests = [
		{ file: 'quick.ahk', test: 'quick', ms: 10 },
		{ file: 'slow.ahk', test: 'slow', ms: 9000 }
	];
	const batches = new BatchJudge(parts(tests, ''));
	const ran = [];
	batches.run = async (_worker, jobs, chosen) => {
		const names = chosen.get(jobs[0]).map(({ test }) => test);
		ran.push(`${jobs.length}: ${names}`);
		const verdict = (job) =>
			job.mutant === mutants[0] && names.includes('slow') ? 'killed' : 'survived';
		return ended({
			states: new Map(jobs.map((job, index) => [index + 1, verdict(job)])),
			killers: new Map(jobs.map((_, index) => [index + 1, { index: 0, by: 'test' }])),
			tests: [tests[1]]
		});
	};
	const told = [];
	await batches.settle(
		mutants.map((mutant) => ({ mutant })),
		({ mutant }, state) => told.push(`${mutants.indexOf(mutant)} ${state}`),
		null
	);
	assert.deepEqual(ran, ['3: quick', '3: quick,slow']);
	// A kill waits for its proof.
	assert.deepEqual(told, ['1 survived', '2 survived', '0 killed']);
	assert.deepEqual([...batches.met], mutants.slice(1), 'every usable test let these live');
}

/** What a stage says: red on one test, or every watched one passed. */
function outcome(red, test, names) {
	return red
		? { state: 'killed', test, passed: new Set() }
		: { state: 'survived', test: null, passed: new Set(names) };
}

/** A mutant judged alone survives only the tests that all judged it. */
async function checkAlone() {
	const test = (name, ms = 1) => ({ file: `${name}.ahk`, test: name, ms });
	const [near, slow, beside] = [test('near'), test('slow', 90000), test('beside')];
	const verdict = async ({ quick = false, met = false, fails = [], kills = null, budget = 0 }) => {
		const lane = new AhkLane({ quick, budget, suite: '', ...keeper() });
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
		lane.once = () => [];
		lane.batches.reaching = lane.reaching;
		if (met) lane.batches.met.add(mutant);
		let mutated = false;
		lane.tree = {
			write: (_worker, _paths, text) => (mutated = text !== mutant.source),
			mend: () => []
		};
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
			const red = mutated && names.has(kills);
			if (mutated && !stages.includes([...names].join('+'))) stages.push([...names].join('+'));
			return outcome(red, kills, names);
		};
		const { state, left } = await lane.judgeMutant(0, mutant, []);
		return `${state}${left ? ` ${left}` : ''}: ${stages}`;
	};
	assert.equal(await verdict({}), 'survived: near,slow,beside', 'every test runs');
	assert.equal(await verdict({ kills: 'slow' }), 'killed: near,slow', 'the slowest one can kill');
	assert.equal(await verdict({ quick: true }), 'not judged 1: near,slow');
	assert.equal(await verdict({ quick: true, met: true }), 'not judged 1: near');
	assert.equal(await verdict({ fails: ['slow', 'slow'] }), 'not judged 1: near,beside');
	assert.equal(await verdict({ budget: 5 }), 'not judged 1: near,beside', 'the time left one out');
	assert.equal(await verdict({ budget: 5, kills: 'near' }), 'killed: near');
	const pair = new AhkLane({ quick: false, suite: '' });
	pair.reaching = () => [[near, beside], []];
	pair.tree = { write() {}, mend: () => [] };
	const runs = [];
	pair.baseline = async (_worker, stage) => ({
		names: new Set(stage.length > 1 ? ['near'] : stage.map(({ test: name }) => name))
	});
	pair.judgeStage = async (_worker, _stage, { names }) => (
		runs.push([...names].join('+')),
		outcome(false, null, names)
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

/** A test whose process ended before it gave any result is named too, not a crash. */
function checkSilentTest() {
	const said = [];
	const { log } = console;
	console.log = (line) => said.push(line);
	try {
		const coverage = { noteRed: () => {} };
		const lane = new AhkLane({ quick: false, suite: '', coverage });
		lane.tell([{ file: 'a.ahk', test: 'silent' }], new Map());
	} finally {
		console.log = log;
	}
	assert.equal(said.length, 1);
	assert.match(said[0], /« silent » fails without any mutant and judges nothing: .*no result/);
}

/** Runs every case. */
async function checkVerdicts() {
	checkBatches();
	await checkRounds();
	await checkBlockedTest();
	await checkFitness();
	await checkComposing();
	await checkKillStates();
	await checkKeptCoverage();
	await checkModuleTests();
	await checkAlone();
	checkSilentTest();
}

module.exports = { checkVerdicts };
