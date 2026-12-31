// tools/test/lib/ahk-kill-state-cases.cjs

/**
 * ==============================================================================
 * MODULE: What A Windows Kill Depends On, Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of a kill kept from an earlier run: it
 * lasts while the test that gave it and all this one uses stay the same, whatever
 * else a merge changes, and no longer.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { BatchJudge } = require('../../mutation/ahk-batch.cjs');
const { openRunner } = require('../../mutation/ahk-runner.cjs');
const { listMutants } = require('../../mutation/mutants.cjs');
const { holds, pending } = require('../../mutation/verdicts.cjs');
const { ended, parts } = require('./ahk-fitness-cases.cjs');

const RUNNER = [
	'#Include framework.ahk',
	'#Include support/residue.ahk',
	'#Include support/used.ahk',
	'#Include support/unused.ahk',
	'#Include support/double.ahk',
	'#Include ../code.ahk',
	'#Include unit/test_killer.ahk',
	'#Include unit/test_other.ahk',
	'RunTests()',
	'; Watchdog: kill the process if RunTests() never ends'
];
const FILES = {
	'../code.ahk': ['Code() {', '\treturn Double()', '}'],
	'../more.ahk': [],
	'framework.ahk': [
		'Test(Name, Callback) {',
		'}',
		'AssertEqual(A, B) {',
		'}',
		'RunTests() {',
		'\tResidue()',
		'}'
	],
	'support/residue.ahk': ['Residue() {', '}'],
	'support/used.ahk': ['Used() {', '}'],
	'support/unused.ahk': ['Unused() {', '}'],
	'support/double.ahk': ['Double() {', '}'],
	'unit/test_killer.ahk': ['Test("killer", () => AssertEqual(Used("story_body.ahk"), Beside()))'],
	'unit/test_other.ahk': ['Beside() {', '}', 'Test("other", () => 1)'],
	'unit/test_apart.ahk': ['Test("apart", () => Unused())'],
	'fixtures/story_body.ahk': ['#Include "stand_in.ahk"'],
	'fixtures/stand_in.ahk': ['Stands() {', '}'],
	'fixtures/other_body.ahk': ['Other() {', '}'],
	'run_all.ahk': RUNNER
};

/** The state of the killing test over a small suite, some files of which are changed. */
function stateOver(suite, changed) {
	for (const [file, lines] of Object.entries({ ...FILES, ...changed })) {
		const at = path.join(suite, file);
		fs.mkdirSync(path.dirname(at), { recursive: true });
		fs.writeFileSync(at, `${lines.join('\n')}\n`);
	}
	const states = openRunner(suite, ['unit/test_apart.ahk']).killStates();
	return states.state('unit/test_killer.ahk');
}

/** What changes the state of a kill, and what does not. */
function checkStates() {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-kill-'));
	try {
		const suite = path.join(root, 'tests');
		const before = stateOver(suite, {});
		const after = (file, lines) => stateOver(suite, { [file]: lines });
		for (const [file, why] of [
			['unit/test_apart.ahk', 'another test'],
			['unit/test_other.ahk', 'another test of a file whose helper it calls'],
			['fixtures/other_body.ahk', 'the child script of another test'],
			['support/unused.ahk', 'a helper it does not name'],
			['support/residue.ahk', 'one only the framework uses to run the tests'],
			['../code.ahk', 'the driver: its own state is part of the verdict']
		])
			assert.equal(after(file, [...FILES[file], '; changed']), before, why);
		const more = RUNNER.toSpliced(5, 0, '#Include ../more.ahk');
		assert.equal(after('run_all.ahk', more), before, 'one more file of the driver');
		for (const [file, why] of [
			['unit/test_killer.ahk', 'the killing test itself'],
			['fixtures/story_body.ahk', 'the child script it runs'],
			['fixtures/stand_in.ahk', 'what this one includes'],
			['support/used.ahk', 'a helper it calls'],
			['support/double.ahk', 'a double the driver calls'],
			['run_all.ahk', 'what the runner does']
		])
			assert.notEqual(after(file, [...FILES[file], '; changed']), before, why);
		const beside = ['Beside() {', '\treturn 1', '}', 'Test("other", () => 1)'];
		assert.notEqual(after('unit/test_other.ahk', beside), before, 'the helper of another test');
		const framework = FILES['framework.ahk'].toSpliced(3, 0, '\treturn A');
		assert.notEqual(after('framework.ahk', framework), before, 'the assertions');
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

/** A batch names the test that killed, and the kill is given up once that test changes. */
async function checkKill() {
	const source = 'F() {\n\treturn 1\n}\n';
	const [mutant] = listMutants(source, 'ahk').map((one) => ({ ...one, source, file: 'k.ahk' }));
	const tests = ['near', 'killer'].map((test) => ({ file: `s/${test}.ahk`, test, ms: 1 }));
	const killedBy = async (by) => {
		const batches = new BatchJudge({
			...parts(tests),
			killStates: (file) => `narrow ${file}`
		});
		batches.launch = async (_worker, _mutant, _text, listed, plan) =>
			ended({
				states: new Map(plan.map(({ number }) => [number, 'killed'])),
				killers: new Map(
					plan.map(({ number }) => [
						number,
						{ index: listed.findIndex(({ test }) => test === 'killer'), by }
					])
				)
			});
		const told = [];
		await batches.settle(
			[{ mutant }],
			(_job, state, _left, killer) => told.push([state, killer]),
			null
		);
		return told;
	};
	assert.deepEqual(await killedBy('test'), [['killed', ['s/killer.ahk', 'narrow s/killer.ahk']]]);
	assert.deepEqual(
		await killedBy('runner'),
		[['killed', ['s/killer.ahk', 'state of s/killer.ahk']]],
		'what the runner found left behind depends on all of it'
	);

	const select = () => ['s/near.ahk', 's/killer.ahk'];
	const judged = { ...mutant, lanes: ['windows'], paths: [], hash: 'h' };
	const left = (changed) => {
		const lane = {
			select,
			hashOf: () => 'wide, changed by the merge',
			killStateOf: (file) => (changed.includes(file) ? 'changed' : `narrow ${file}`)
		};
		const known = { state: 'killed', tests: [['s/killer.ahk', 'narrow s/killer.ahk']] };
		const one = { ...judged };
		const todo = pending('windows', lane, [one], { get: () => known }).length;
		assert.equal(Boolean(one.kept), todo === 0, 'a kept verdict is counted');
		return todo;
	};
	assert.equal(left([]), 0, 'the kill lasts although everything else moved');
	assert.equal(left(['s/near.ahk']), 0, 'as it does when another of its tests changes');
	assert.equal(left(['s/killer.ahk']), 1, 'a changed killing test judges it again');
	const survivor = { state: 'survived', tests: [['a', 'narrow']] };
	assert.equal(
		holds(
			survivor,
			['a'],
			() => 'wide',
			() => 'narrow'
		),
		false,
		'a survivor depends on the whole state of its tests'
	);
}

/** Runs every case. */
async function checkKillStates() {
	checkStates();
	await checkKill();
}

module.exports = { checkKillStates };
