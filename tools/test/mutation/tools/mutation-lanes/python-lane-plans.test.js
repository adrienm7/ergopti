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

test('a red test is asked again alone, with the mutant, then once on a comment', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const killed = { state: 'killed', file: 'test_b.py', unit: 'one' };
		const survived = { state: 'survived' };
		const asked = judges(python, [killed, killed, survived, killed]);
		for (const turn of [1, 2])
			assert.deepEqual(
				await python.judge(0, ['test_b.py'], undefined, mutant),
				{ state: 'killed', tests: ['test_b.py'] },
				`${turn}`
			);
		assert.deepEqual(
			asked.map(({ use }) => use),
			['judge', 'judge', 'judge', 'judge', 'judge']
		);
		for (const at of [1, 2, 4]) assert.deepEqual(asked[at].files, [['test_b.py', ['one']]]);
	})
);

test('a test red on the comment alone is left out, the others still judge', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const killed = { state: 'killed', file: 'test_a.py', unit: 'one' };
		const asked = judges(python, [killed, killed, killed, { state: 'survived' }]);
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

test('a test that passes at its second run with the mutant kills nothing', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const red = (file, name) => ({ state: 'killed', file, unit: name });
		const green = { state: 'survived' };
		const [log, said] = [console.log, []];
		console.log = (text) => said.push(text);
		try {
			const asked = judges(python, [red('test_a.py', 'one'), green, green]);
			const verdict = await python.judge(0, ['test_a.py'], undefined, mutant);
			assert.deepEqual(verdict, { state: 'survived', tests: ['test_a.py'] });
			assert.deepEqual(asked.at(-1).files, [
				['test_b.py', ['one']],
				['test_a.py', ['two']]
			]);
			const why = 'failed once with a mutant, then passed with the same one';
			assert.deepEqual(said, [`  not believed, test_a.py: one: ${why}`]);
			said.length = 0;
			// A file that fails to load now and then is given up at the second time.
			const broken = red('test_a.py', null);
			const next = judges(python, [broken, green, broken, green, green]);
			await python.judge(0, ['test_a.py'], undefined, mutant);
			assert.deepEqual(
				next.map(({ files }) => files.map(([file, names]) => `${file} ${names}`)),
				[
					['test_b.py one', 'test_a.py one,two'],
					['test_a.py '],
					['test_b.py one', 'test_a.py one,two'],
					['test_a.py '],
					['test_b.py one']
				]
			);
			assert.deepEqual(said, [`  not believed, test_a.py: the file: ${why}`]);
		} finally {
			console.log = log;
		}
	})
);

test('a file that does not load loses all its tests for that source', { skip }, () =>
	withPlans(async ({ python, unit, keep }) => {
		keep('test_a.py', [unit('one', 5), unit('two', 6)]);
		keep('test_b.py', [unit('one', 7)]);
		const broken = { state: 'killed', file: 'test_a.py', unit: null };
		const asked = judges(python, [broken, broken, broken, { state: 'survived' }]);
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

test(
	'the tests of a plan run the quickest first, whatever order they were measured in',
	{
		skip
	},
	() =>
		withPlans(({ python, unit, keep }) => {
			keep('test_a.py', [unit('slower', 30), unit('quickest', 5), unit('middle', 10)]);
			const [plan] = python.reaching(PATHS, at(2));
			assert.deepEqual(
				plan.units.map(([name]) => name),
				['quickest', 'middle', 'slower']
			);
		})
);

test(
	'a file that does not load keeps its tests that reached nothing of the mutant',
	{
		skip
	},
	() =>
		withPlans(async ({ python, unit, keep }) => {
			// test_b.py shares a test name with a test of test_a.py that misses line 2:
			// only the planned tests of the broken file may be left out, by their own file.
			keep('test_a.py', [unit('one', 5), unit('three', 6, [5])]);
			keep('test_b.py', [unit('three', 7)]);
			const broken = { state: 'killed', file: 'test_a.py', unit: null };
			const asked = judges(python, [broken, broken, broken, { state: 'survived' }]);
			const log = console.log;
			console.log = () => {};
			try {
				await python.judge(0, ['test_a.py'], undefined, mutant);
				await python.judge(0, ['test_a.py'], undefined, { ...at(5), paths: PATHS });
			} finally {
				console.log = log;
			}
			assert.deepEqual(asked.at(-1).files, [['test_a.py', ['three']]]);
		})
);

test(
	'a test trusted on the comment of one source is asked again for another',
	{ skip },
	async () => {
		const made = await lane({
			files: { 'mod.py': 'LIMIT = 3\n', 'other.py': 'WIDTH = 4\n', 'test_a.py': 'import mod\n' }
		});
		const { made: python } = made;
		try {
			python.coverage.clear();
			const lines = Object.fromEntries([...python.digests.values()].map((digest) => [digest, [2]]));
			python.keep('test_a.py', {
				units: [{ name: 'one', green: true, ms: 5, lines }],
				ms: 1,
				library: [],
				lines: {}
			});
			const killed = { state: 'killed', file: 'test_a.py', unit: 'one' };
			const green = { state: 'survived' };
			const asked = judges(python, [killed, killed, green, killed, killed, green]);
			for (const paths of [['mod.py'], ['other.py']])
				assert.deepEqual(await python.judge(0, ['test_a.py'], undefined, { ...at(2), paths }), {
					state: 'killed',
					tests: ['test_a.py']
				});
			// A comment changes each source apart: each one needs its own control.
			assert.equal(asked.length, 6);
		} finally {
			made.dispose();
		}
	}
);
