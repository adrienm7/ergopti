// tools/test/lib/ahk-composing-cases.cjs

/**
 * ==============================================================================
 * MODULE: Batches Composed By Cost, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the processes the AutoHotkey lane
 * shares its mutants between: a test is tried once for a state of its source, and
 * what is known of it never lets a mutant survive a test that can kill it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { BatchJudge } = require('../../mutation/ahk-batch.cjs');
const { BATCH, composeBatches, PAID_MS } = require('../../mutation/ahk-compose.cjs');
const { openMutants, readSteps, refusalOf } = require('../../mutation/ahk-steps.cjs');
const { placeFinder, weave } = require('../../mutation/ahk-weave.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');
const { ended, keeper, parts } = require('./ahk-fitness-cases.cjs');

const SOURCE = 'F(A) {\n\tif A\n\t\treturn 1\n\treturn 2\n}\n';
const named = (test, ms = 1) => ({ file: `s/${test}.ahk`, test, ms });

/** Mutants go together when they meet the same tests, and apart when these cost too much. */
function checkComposition() {
	const [quick, long, other] = [named('quick'), named('long', PAID_MS), named('other', PAID_MS)];
	const meets = { a: [long], b: [other], c: [long], d: [quick], e: [] };
	const shared = (price) =>
		composeBatches(Object.keys(meets), (job) => meets[job], price)
			.map((batch) => batch.join(''))
			.join(' ');
	const tried = ({ ms }) => ({ trial: ms, run: 0 });
	assert.equal(shared(tried), 'ac b de', 'the tries of a test are paid once');
	const known = ({ ms }) => ({ trial: 0, run: ms });
	assert.equal(shared(known), 'a c b de', 'a known test costs its run for each mutant');
	const both = ({ test, ms }) =>
		test === 'quick' ? { trial: 0, run: 9 } : { trial: 2 * ms, run: 0 };
	const slow = composeBatches([1, 2, 3], () => [long, quick], both);
	assert.deepEqual(slow, [[1, 2, 3]], 'long tries, once paid, never send the next ones apart');
	const capped = composeBatches([1, 2, 3, 4], () => [long], known, PAID_MS / 2);
	assert.deepEqual(
		capped,
		[
			[1, 2],
			[3, 4]
		],
		'a mutant costs no more than the time it is given'
	);
	const many = Array.from({ length: BATCH + 1 }, (_, index) => index);
	const sizes = composeBatches(many, () => [quick], tried).map(({ length }) => length);
	assert.deepEqual(sizes, [BATCH, 1], 'no mutant is left out');
}

/** Every script of a source notes the same places, whichever mutants it holds. */
function checkNotes() {
	const mutants = listMutants(SOURCE, 'ahk');
	const all = weave(SOURCE, mutants, '');
	const at = placeFinder(SOURCE);
	for (const [index, place] of all.places) assert.equal(at(mutants[index]), place);
	const noted = new Set(all.places.values());
	assert.ok(noted.size > 1);
	const notes = (text) => [...text.matchAll(/Met\[(\d+)\]/g)].map(([, place]) => Number(place));
	const one = weave(SOURCE, mutants.slice(0, 1), '', false, noted);
	assert.deepEqual(notes(one.text), notes(all.text));
	assert.deepEqual(notes(weave(SOURCE, mutants.slice(0, 1), '').text).length, 1);
}

/** A batch judge whose processes reach the places given for each test. */
function judgeOver(tests, reached, kept, state = 'state') {
	const batches = new BatchJudge({
		...parts(tests),
		cache: keeper(kept).cache,
		killStates: (file) => `${state} of ${file}`
	});
	const ran = [];
	batches.launch = async (_worker, _mutant, _text, listed, plan, learn) => {
		ran.push(
			`${plan.length}: ${listed.map(({ test, tries }) => `${test} ${tries}`).join(',') || 'none'}`
		);
		listed.forEach(({ test }, index) => learn(index, reached[test] ?? 'any'));
		return ended({
			states: new Map(plan.map(({ number }) => [number, 'survived']))
		});
	};
	return { batches, ran };
}

/** A test is tried once for a state of the source and of the test, whatever ends the run. */
async function checkMemory() {
	const mutants = listMutants(SOURCE, 'ahk').map((mutant) => ({
		...mutant,
		source: SOURCE,
		file: 'compose.ahk'
	}));
	const at = placeFinder(SOURCE);
	const [first] = mutants;
	const last = mutants.findLast((mutant) => at(mutant) !== at(first));
	const jobs = [first, last].map((mutant) => ({ mutant }));
	const tests = [named('near'), named('far'), named('child')];
	const reached = {
		near: `${at(first)}-${at(first)}`,
		far: `${at(last)}-${at(last)}`,
		child: 'any'
	};
	const kept = new Map();
	const settle = async (over, known = kept, state) => {
		const { batches, ran } = judgeOver(over, reached, known, state);
		const told = [];
		await batches.settle(jobs, (_job, verdict) => told.push(verdict), null);
		assert.deepEqual(told, ['survived', 'survived']);
		assert.equal(batches.met.size, 2, 'every test that can kill them judged them');
		return { batches, ran };
	};
	assert.deepEqual((await settle(tests)).ran, ['2: near 2,far 2,child 2']);
	const { batches, ran } = await settle(tests);
	assert.deepEqual(ran, ['2: near 0,child 0,far 0'], 'the next run tries none of them again');
	const asked = (mutant) => batches.asked(mutant).map(({ test }) => test);
	assert.deepEqual(asked(first), ['near', 'child']);
	assert.deepEqual(asked(last), ['far', 'child'], 'one nobody counted meets every mutant');
	assert.deepEqual((await settle([...tests, named('new')], kept)).ran, [
		'2: near 0,child 0,new 2,far 0'
	]);
	assert.deepEqual((await settle(tests, kept, 'changed')).ran, ['2: near 2,far 2,child 2']);

	const { fitness } = batches;
	fitness.suspect(first, tests[0]);
	assert.equal(fitness.tries(first, tests[0], 2), 1, 'one that failed alone is tried again');
	fitness.learn(first, tests[0], reached.far);
	assert.ok(fitness.mayKill(first, tests[0], at(first)), 'a place once evaluated stays');
	assert.ok(fitness.mayKill(last, tests[0], at(last)));
}

/** A mutant is no survivor while a test that may kill it was left out. */
async function checkLeftOut() {
	const [mutant] = listMutants(SOURCE, 'ahk').map((one) => ({
		...one,
		source: SOURCE,
		file: 'left.ahk'
	}));
	const place = placeFinder(SOURCE)(mutant);
	const met = async (slow) => {
		const tests = [named('near'), named('slow', 9000)];
		const reached = { near: `${place}-${place}`, slow };
		const { batches } = judgeOver(tests, reached, new Map());
		if (slow) batches.fitness.learn(mutant, tests[1], slow);
		await batches.round(
			[{ mutant }],
			() => tests.slice(0, 1),
			() => {},
			null
		);
		return batches.met.has(mutant);
	};
	assert.equal(await met(null), false, 'nothing is known of it');
	assert.equal(await met('any'), false);
	assert.equal(await met(`${place}-${place}`), false);
	assert.equal(await met('none'), true, 'it evaluates no place of the source');
}

/** A line that only notes a place never condemns the mutants: they run without the notes. */
async function checkRefusedNote() {
	const mutants = listMutants(SOURCE, 'ahk').map((one) => ({
		...one,
		source: SOURCE,
		file: 'refused.ahk'
	}));
	const tests = [named('near')];
	const { batches, ran } = judgeOver(tests, { near: '1-1' }, new Map());
	const { launch } = batches;
	const scripts = [];
	batches.launch = async (worker, mutant, text, listed, plan, learn) => {
		scripts.push(text);
		const result = await launch(worker, mutant, text, listed, plan, learn);
		if (scripts.length > 1) return result;
		const line = text.split('\n').findLastIndex((row) => row.includes('.Met['));
		return { ...result, states: new Map(), refusedLine: line + 1 };
	};
	const told = [];
	const jobs = [{ mutant: mutants[0] }];
	await batches.round(
		jobs,
		() => tests,
		(_job, state) => told.push(state),
		null
	);
	assert.equal(ran.length, 2);
	const notes = scripts.map((text) => text.split('.Met[').length - 1);
	assert.ok(notes[0] > 1);
	assert.equal(notes[1], 1);
	assert.deepEqual(told, ['survived']);
	assert.ok(batches.mayKill(mutants.at(-1), tests[0]), 'and nothing is concluded of the others');
}

/** A test no process tried here is suspected before the mutant it was given. */
function checkSuspect() {
	const suspected = readSteps('ready\n7\tstarted\nsuspect\t2\n');
	assert.deepEqual([suspected.suspect, suspected.stopped], [1, null], 'the mutant is not blamed');
	assert.deepEqual(
		openMutants({ woven: [0, 6], owners: [] }, { ...suspected, refusedLine: null, output: '' }),
		[[0, 6]],
		'it is judged again once the test is tried'
	);
	assert.equal(readSteps('ready\ntried\t1\t3-').tried.size, 0, 'a line still being written');
}

/** What a child script prints while tests run is no refusal of the woven script. */
function checkChildWarning() {
	const warning =
		'subject.ahk (30) : ==> Warning: This variable appears to never be assigned a value.';
	assert.equal(refusalOf(readSteps(''), warning), 30, 'a script that never started');
	assert.equal(refusalOf(readSteps('ready\n'), warning), null);
	assert.equal(refusalOf(readSteps('ready\n1\tstarted\n1\tsurvived\ndone\n'), warning), null);
}

/** A mutant that never ends says nothing of its tests; every one that does so in a row, of one of them. */
async function checkStuck() {
	const mutants = listMutants(SOURCE, 'ahk').map((one) => ({
		...one,
		source: SOURCE,
		file: 'stuck.ahk'
	}));
	const tests = [named('near'), named('far')];
	const { batches, ran } = judgeOver(tests, { near: 'any', far: 'any' }, new Map());
	const { launch } = batches;
	await batches.round(
		[{ mutant: mutants[0] }],
		() => tests,
		() => {},
		null
	);
	const run = async (stuck) => {
		batches.launch = async (...given) => {
			const result = await launch(...given);
			const [, , , , plan] = given;
			return stuck ? { ...result, states: new Map(), stopped: plan[0].number } : result;
		};
		await batches.round(
			[{ mutant: mutants[1] }],
			() => tests,
			() => {},
			null
		);
		return ran.at(-1);
	};
	assert.equal(await run(true), '1: near 0,far 0');
	assert.equal(await run(false), '1: near 0,far 0', 'its tests are not tried again for it');
	await run(true);
	await run(true);
	assert.equal(
		await run(true),
		'1: near 1,far 1',
		'two in a row: one of the tests may hang by itself'
	);
	assert.equal(await run(true), '1: near 0,far 0', 'they passed, so the mutants are the cause');
}

/** Runs every case. */
async function checkComposing() {
	checkComposition();
	checkNotes();
	checkSuspect();
	checkChildWarning();
	await checkStuck();
	await checkMemory();
	await checkLeftOut();
	await checkRefusedNote();
}

module.exports = { checkComposing };
