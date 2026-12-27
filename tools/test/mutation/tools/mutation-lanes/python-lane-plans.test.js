// tools/test/mutation/tools/mutation-lanes/python-lane-plans.test.js

/**
 * ==============================================================================
 * MODULE: Plans of the Python Lane
 * DESCRIPTION:
 * In what order and with what limits the tests reaching a mutant are asked for,
 * and which red test is allowed to count. The servers are stand-ins.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { lane, skip } from './lib/fake-python-lane.js';

const PATHS = ['mod.py'];

/** Runs a body over a lane with no coverage yet; `keep` adds a measured file. */
async function withPlans(body) {
	const made = await lane();
	const { made: python } = made;
	python.coverage.clear();
	const digest = python.digests.get('mod.py');
	const unit = (name, ms, lines = [2]) => ({ name, green: true, ms, lines: { [digest]: lines } });
	const keep = (file, units, { ms = 1, lines = [] } = {}) =>
		python.keep(file, { units, ms, library: [], lines: { [digest]: lines } });
	try {
		await body({ python, unit, keep });
	} finally {
		made.dispose();
	}
}

const at = (first, last = first, uses = []) => ({ span: [first, last], uses, source: 'x\n' });

test('a test may take twelve times its own time, ten seconds at least', { skip }, () =>
	withPlans(({ python, unit, keep }) => {
		keep('test_a.py', [unit('quick', 5), unit('long', 900)], { ms: 2000 });
		const [plan] = python.reaching(PATHS, at(2));
		assert.deepEqual(plan.units, [
			['quick', 10],
			['long', 10.8]
		]);
		assert.equal(plan.limit, 24);
	})
);

test('a statement over several lines is reached by any of them', { skip }, () =>
	withPlans(({ python, unit, keep }) => {
		keep('test_a.py', [unit('third', 5, [6]), unit('after', 5, [7])]);
		const [plan] = python.reaching(PATHS, at(4, 6));
		assert.deepEqual(
			plan.units.map(([name]) => name),
			['third']
		);
	})
);

test('readers of the name run first, then the others, the slow ones last', { skip }, () =>
	withPlans(({ python, unit, keep }) => {
		keep('test_slow.py', [unit('slow', 1001, [2, 9])]);
		keep('test_edge.py', [unit('second', 1000, [2])]);
		keep('test_b.py', [unit('other', 40)], { ms: 30 });
		keep('test_c.py', [unit('one', 30), unit('two', 30)], { ms: 1 });
		keep('test_r.py', [unit('reader', 500, [2, 9])]);
		const plans = python.reaching(PATHS, at(2, 2, [9]));
		assert.deepEqual(
			plans.map(({ file, rank, total }) => [file, rank, total]),
			[
				['test_r.py', 0, 501],
				['test_c.py', 1, 61],
				['test_b.py', 1, 70],
				['test_edge.py', 1, 1001],
				['test_slow.py', 2, 1002]
			]
		);
	})
);

/**
 * A judge that answers each request in turn; the uses and requests are kept.
 * @param {object} python The lane.
 * @param {object[]} answers Verdicts, the last one repeated.
 */
function judges(python, answers) {
	const asked = [];
	python.server = (worker, use) => ({
		request: async (request) => {
			asked.push({
				use,
				files: request.files.map(({ file, units }) => [file, units.map(([n]) => n)])
			});
			return answers.length > 1 ? answers.shift() : answers[0];
		}
	});
	return asked;
}

const mutant = { ...at(2), paths: PATHS };

test('a red test is asked again alone, once, on the source with a comment', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const killed = { state: 'killed', file: 'test_b.py', unit: 'one' };
		const survived = { state: 'survived' };
		const asked = judges(python, [killed, survived, killed]);
		for (const turn of [1, 2])
			assert.deepEqual(
				await python.judge(0, ['test_b.py'], undefined, mutant),
				{ state: 'killed', tests: ['test_b.py'] },
				`${turn}`
			);
		assert.deepEqual(
			asked.map(({ use }) => use),
			['judge', 'judge', 'judge']
		);
		assert.deepEqual(asked[1].files, [['test_b.py', ['one']]]);
	})
);

test('a test red on the comment alone is left out, the others still judge', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const killed = { state: 'killed', file: 'test_a.py', unit: 'one' };
		const asked = judges(python, [killed, killed, { state: 'survived' }]);
		const log = console.log;
		console.log = () => {};
		try {
			assert.deepEqual(await python.judge(0, ['test_a.py'], undefined, mutant), {
				state: 'survived',
				tests: ['test_a.py']
			});
		} finally {
			console.log = log;
		}
		assert.deepEqual(asked.at(-1).files, [
			['test_a.py', ['two']],
			['test_b.py', ['one']]
		]);
	})
);

test('a file that does not load loses all its tests for that source', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const broken = { state: 'killed', file: 'test_a.py', unit: null };
		const asked = judges(python, [broken, broken, { state: 'survived' }]);
		const log = console.log;
		console.log = () => {};
		try {
			await python.judge(0, ['test_a.py'], undefined, mutant);
		} finally {
			console.log = log;
		}
		assert.deepEqual(asked.at(-1).files, [['test_b.py', ['one']]]);
	})
);
