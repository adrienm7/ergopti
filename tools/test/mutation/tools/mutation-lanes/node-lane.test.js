// tools/test/mutation/tools/mutation-lanes/node-lane.test.js

/**
 * ==============================================================================
 * MODULE: Node Lane Verdicts
 * DESCRIPTION:
 * Which checks judge, which are left out and why, in what order they run, and
 * what a mutant's run says. A check counted that never judged is a false
 * survivor; a red or slow one counted as a kill is a false kill.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { copyTree, repository, write } from './lib/repository.js';
import { SCRIPT, SOURCE, openSumLane, subtraction } from './lib/sum-lane.js';
import repoPaths from '../../../../lib/repo-paths.cjs';

const GOOD = "if (require('./sample/sum.cjs')(1, 2) !== 3) process.exit(1);\n";

/**
 * A lane over a small repository.
 * @param {object} checks Check file name to its text.
 */
async function laneOf(checks, { entries = new Map(), options = {}, files = {} } = {}) {
	const all = { [SCRIPT]: SOURCE, ...checks, ...files };
	const made = repository(all);
	const root = copyTree(made.source, path.join(made.base, 'w0'));
	const said = [];
	const log = console.log;
	console.log = (text) => said.push(text);
	try {
		const lane = await openSumLane(
			{ source: made.source, root, files: Object.keys(all), checks, entries },
			options
		);
		return { ...made, root, lane, said, entries };
	} catch (error) {
		made.dispose();
		throw error;
	} finally {
		console.log = log;
	}
}

/** The names of the checks left out, with their reasons. */
function leftOut(lane) {
	const mutant = { file: SCRIPT };
	lane.annotate([mutant]);
	return mutant.unrun;
}

test('a red check and one that runs too long are left out and named', async () => {
	const made = await laneOf(
		{
			'good.cjs': GOOD,
			'red.cjs': `${GOOD}process.exit(1);\n`,
			'slow.cjs': `${GOOD}setTimeout(() => {}, 60000);\n`
		},
		{ options: { ceiling: 1 } }
	);
	try {
		const { lane, said, entries } = made;
		assert.deepEqual([...lane.checks.keys()], ['good.cjs']);
		assert.deepEqual(leftOut(lane), [
			'red.cjs (red without any mutant)',
			'slow.cjs (over the ceiling)'
		]);
		assert.deepEqual([...entries.keys()], ['good.cjs', 'slow.cjs']);
		assert.equal(entries.get('slow.cjs').over, 1000);
		assert.deepEqual(entries.get('slow.cjs').scripts, {});
		assert.deepEqual(said, [
			'  node: 3 checks to measure',
			'  node: 1 checks can judge, 2 left out'
		]);
		assert.equal(lane.hashOf('slow.cjs'), null);
		assert.match(lane.hashOf('good.cjs'), /^[0-9a-f]{16}$/);
	} finally {
		made.dispose();
	}
});

test('a check alone on the host or announced too long never runs', async () => {
	const checks = [
		{ name: 'alone', args: ['good.cjs'], script: 'good.cjs', seconds: 0, exclusive: true },
		{ name: 'long', args: ['good.cjs'], script: 'good.cjs', seconds: 21 },
		{ name: 'limit', args: ['good.cjs'], script: 'good.cjs', seconds: 20 }
	];
	const made = await laneOf({ 'good.cjs': GOOD }, { options: { checks } });
	try {
		assert.deepEqual([...made.lane.checks.keys()], ['limit']);
		assert.deepEqual(leftOut(made.lane), [
			'alone (runs alone on the host)',
			'long (over the ceiling)'
		]);
	} finally {
		made.dispose();
	}
});

test('a survivor names only the left out checks that reach its file', async () => {
	const checks = { 'good.cjs': GOOD, 'red.cjs': 'process.exit(1); // sum.cjs\n', 'far.cjs': GOOD };
	const made = await laneOf(
		{ ...checks, 'red.cjs': "require('./sample/sum.cjs'); process.exit(1);\n" },
		{ files: { 'sample/other.cjs': '' } }
	);
	try {
		const other = [{ file: 'sample/other.cjs' }, { file: SCRIPT }, { file: SCRIPT }];
		made.lane.annotate(other);
		assert.deepEqual(
			other.map(({ unrun }) => unrun.length),
			[0, 1, 1]
		);
	} finally {
		made.dispose();
	}
});

test('the checks reaching a file are walked once for all its survivors', async () => {
	// A run can leave hundreds of survivors in one file: the naming graph is walked once.
	const made = await laneOf({ 'good.cjs': GOOD });
	try {
		const walked = [];
		const { reaching } = made.lane;
		made.lane.reaching = (file) => {
			walked.push(file);
			return reaching(file);
		};
		made.lane.annotate([{ file: SCRIPT }, { file: 'sample/other.cjs' }, { file: SCRIPT }]);
		assert.deepEqual(walked, [SCRIPT, 'sample/other.cjs']);
	} finally {
		made.dispose();
	}
});

test('a lane no check reaches is refused, and checks can be filtered', async () => {
	await assert.rejects(
		laneOf({ 'good.cjs': GOOD }, { options: { tests: () => false } }),
		/the node lane selects no check/
	);
	await assert.rejects(laneOf({ 'good.cjs': 'process.exit(0);\n' }), /selects no check/);
});

test('without a list of checks, the lane takes those of its repository', async () => {
	const known = `${repoPaths.rel('tools.test')}/test-known.cjs`;
	const suite = {
		schema_version: 1,
		feature: 'sample',
		checks: [
			{ id: 'sum', ordinal: 1, name: 'sum', cmd: 'node', args: ['sum.cjs'], repro: 'node sum.cjs' }
		]
	};
	const asked = [];
	const opened = laneOf(
		{ 'sum.cjs': GOOD },
		{
			files: {
				[known]: `require('../../${SCRIPT}');\n`,
				[`${repoPaths.rel('tools.test')}/features/sample/suite.json`]: JSON.stringify(suite)
			},
			options: { checks: undefined, tests: (script) => asked.push(script) && false }
		}
	);
	await assert.rejects(opened, /the node lane selects no check/);
	assert.deepEqual(asked, ['sum.cjs', known], 'a registered check, then a test file not yet one');
});

test('closing the lane leaves the sandboxes the other lanes still use', async () => {
	const made = await laneOf({ 'good.cjs': GOOD });
	try {
		made.lane.dispose();
		assert.equal(fs.readFileSync(path.join(made.root, SCRIPT), 'utf8'), SOURCE);
		assert.equal((await made.lane.judgeMutant(0, subtraction(), ['good.cjs'])).state, 'killed');
	} finally {
		made.dispose();
	}
});

test('a measure is kept while every script it ran is the same', async () => {
	const entries = new Map();
	const counting = `${GOOD}require('node:fs').appendFileSync(process.env.COUNT || '/dev/null', 'x');\n`;
	const made = await laneOf({ 'good.cjs': counting }, { entries });
	try {
		const open = async () => {
			const again = await laneOf({ 'good.cjs': counting }, { entries });
			again.dispose();
			return again.lane;
		};
		const entry = entries.get('good.cjs');
		await open();
		assert.equal(entries.get('good.cjs'), entry);
		entry.files[0][1] = 'changed';
		await open();
		assert.notEqual(entries.get('good.cjs'), entry);
	} finally {
		made.dispose();
	}
});

test('a kept measure over a lower ceiling is taken again, another is trusted', async () => {
	const entries = new Map();
	const made = await laneOf({ 'good.cjs': GOOD }, { entries });
	const measured = entries.get('good.cjs');
	made.dispose();
	const open = async (entry, ceiling) => {
		entries.set('good.cjs', entry);
		const again = await laneOf({ 'good.cjs': GOOD }, { entries, options: { ceiling } });
		again.dispose();
		return { again: entries.get('good.cjs'), checks: [...again.lane.checks.keys()] };
	};
	const over = { ...measured, over: 5000 };
	assert.equal((await open(over, 30)).again.over, undefined);
	assert.equal((await open(over, 30)).checks.length, 1);
	assert.equal((await open(over, 5)).again, over);
	assert.deepEqual((await open(over, 5)).checks, []);
	assert.equal((await open(over, 4)).again, over);
	const slow = { ...measured, ms: 6000 };
	assert.deepEqual((await open(slow, 2)).checks, ['good.cjs']);
	assert.deepEqual((await open({ ...measured, ms: 6001 }, 2)).checks, []);
});

test('the checks of a place run quickest and deadliest first', async () => {
	const made = await laneOf({ 'good.cjs': GOOD });
	try {
		const { lane } = made;
		lane.checks.clear();
		const check = (name, ms, ranges, file = SCRIPT) =>
			lane.checks.set(name, { name, ms, scripts: { [file]: { ranges } } });
		check('slow', 300, [[10, 20]]);
		check('quick', 100, [
			[0, 5],
			[10, 20]
		]);
		check('deadly', 200, [[10, 11]]);
		check('elsewhere', 1, [[10, 20]], 'sample/other.cjs');
		lane.kills.set('deadly', 3);
		const at = (reach, paths = [SCRIPT]) => lane.select(paths, { reach });
		assert.deepEqual(at(10), ['deadly', 'quick', 'slow']);
		assert.deepEqual(at(20), []);
		assert.deepEqual(at(19), ['quick', 'slow']);
		assert.deepEqual(at(9), []);
		assert.deepEqual(at(4), ['quick']);
		assert.deepEqual(at(10, ['sample/other.cjs', 'sample/none.cjs']), ['elsewhere']);
		assert.deepEqual(lane.loads(['const a = 1;', 'const a = ;']), [true, false]);
	} finally {
		made.dispose();
	}
});

/** Judges the sample mutant with these checks, after opening the lane. */
async function judge(checks, names = Object.keys(checks), options = {}) {
	const made = await laneOf(checks, { options });
	const log = console.log;
	const said = [];
	console.log = (text) => said.push(text);
	try {
		const verdict = await made.lane.judgeMutant(0, subtraction(), names);
		assert.equal(fs.readFileSync(path.join(made.root, SCRIPT), 'utf8'), SOURCE);
		return { verdict, said, lane: made.lane };
	} finally {
		console.log = log;
		made.dispose();
	}
}

test('a mutant is killed by the first check that fails and no other runs', async () => {
	const later = `${GOOD}`;
	const { verdict, lane } = await judge({ 'good.cjs': GOOD, 'later.cjs': later });
	assert.deepEqual(verdict, { state: 'killed', tests: ['good.cjs'] });
	assert.equal(lane.kills.get('good.cjs'), 1);
	assert.equal(lane.kills.has('later.cjs'), false);
});

test('a mutant every check passes on survives, naming those that ran', async () => {
	const blind = "require('./sample/sum.cjs')(1, 2);\n";
	const { verdict } = await judge({ 'blind.cjs': blind, 'deaf.cjs': blind });
	assert.deepEqual(verdict, { state: 'survived', tests: ['blind.cjs', 'deaf.cjs'] });
});

test('a mutant that hangs a check is a timeout', async () => {
	const hang = `if (require('./sample/sum.cjs')(1, 2) !== 3) setInterval(() => {}, 1000);\n`;
	const { verdict } = await judge({ 'hang.cjs': hang }, ['hang.cjs'], { minTimeoutMs: 1500 });
	assert.deepEqual(verdict, { state: 'timeout', tests: ['hang.cjs'] });
});

test('a check red without any mutant here never judges', async () => {
	const flaky = `${GOOD}if (require('node:fs').existsSync('../flag')) process.exit(1);\n`;
	const made = await laneOf({ 'good.cjs': flaky });
	const log = console.log;
	const said = [];
	try {
		write(made.base, { flag: '' });
		made.lane.passed.clear();
		console.log = (text) => said.push(text);
		const verdict = await made.lane.judgeMutant(0, subtraction(), ['good.cjs']);
		assert.deepEqual(verdict, { state: 'uncovered', tests: [] });
		assert.equal(await made.lane.passes('good.cjs'), false);
		assert.deepEqual(said, ['  red without any mutant, left out: good.cjs']);
	} finally {
		console.log = log;
		made.dispose();
	}
});

test('the time a check may take grows with its own, never below the floor', async () => {
	const made = await laneOf({ 'good.cjs': GOOD });
	try {
		const { lane } = made;
		lane.checks.set('x', { ms: 5 });
		assert.equal(lane.timeout('x'), 10000);
		lane.checks.set('x', { ms: 2000 });
		assert.equal(lane.timeout('x'), 20000);
		assert.equal(lane.fileHash('sample/absent.cjs'), 'absent');
		assert.equal(lane.ceilingMs, 20000);
	} finally {
		made.dispose();
	}
});

const EVALUATE = `const vm = require('node:vm');
const file = require('node:path').resolve('sample/sum.cjs');
const box = { module: {} };
vm.runInNewContext(require('node:fs').readFileSync(file, 'utf8'), box, { filename: file });
`;
const TEXT = `const text = require('node:fs').readFileSync('sample/sum.cjs', 'utf8');
`;
const UNTOUCHED = 'if (!text.includes("a + b")) process.exit(1);\n';
const LOAD = "require('./sample/sum.cjs')(1, 2);\n";

test('the disk keeps its text where the hook can serve the mutant', async () => {
	const { verdict, said } = await judge({ 'reads.cjs': `${LOAD}${TEXT}${UNTOUCHED}` });
	assert.deepEqual(verdict, { state: 'survived', tests: ['reads.cjs'] });
	assert.deepEqual(said, []);
});

test('a script only evaluated gets the mutant on disk, and that kill counts', async () => {
	const check = `${EVALUATE}if (box.module.exports(1, 2) !== 3) process.exit(1);\n`;
	const { verdict, said } = await judge({ 'evaluates.cjs': `// sum.cjs\n${check}` }, [
		'evaluates.cjs'
	]);
	assert.deepEqual(verdict, { state: 'killed', tests: ['evaluates.cjs'] });
	assert.deepEqual(said, []);
});

test('a kill seen by running the script is not one of the disk alone', async () => {
	const check = `${GOOD}${EVALUATE}`;
	const { verdict, said } = await judge({ 'both.cjs': check });
	assert.deepEqual(verdict, { state: 'killed', tests: ['both.cjs'] });
	assert.deepEqual(said, []);
});

test('a check failing only once the disk holds the mutant is told apart', async () => {
	const check = `${LOAD}${EVALUATE}${TEXT}${UNTOUCHED}`;
	const { verdict, said } = await judge({ 'mixed.cjs': check });
	assert.deepEqual(verdict, { state: 'killed', tests: ['mixed.cjs'], diskOnly: true });
	assert.deepEqual(said, ['  killed on disk only: sample/sum.cjs:2: mixed.cjs']);
});

test('what the first run of a mixed check left does not reach the second', async () => {
	const once = `const fs = require('node:fs');
if (fs.existsSync('left')) process.exit(1);
fs.writeFileSync('left', '');
${LOAD}${EVALUATE}`;
	const { verdict } = await judge({ 'once.cjs': once });
	assert.deepEqual(verdict, { state: 'survived', tests: ['once.cjs'] });
});

test('one check never measures what an earlier one executed', async () => {
	const made = await laneOf({ 'a.cjs': GOOD, 'b.cjs': '// sum.cjs\n' });
	try {
		assert.deepEqual(made.lane.select([SCRIPT], subtraction()), ['a.cjs']);
	} finally {
		made.dispose();
	}
});
