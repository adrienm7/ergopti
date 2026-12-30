// tools/test/mutation/tools/mutation-ahk/batch-process.test.js

/**
 * ==============================================================================
 * MODULE: The Process That Judges A Batch
 * DESCRIPTION:
 * What a judging process is given, how its steps are read while it writes them, how
 * long it may stay silent, and that the copy is whole again after it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { BatchJudge, limitAfter } from '../../../../mutation/ahk-batch.cjs';
import { skip, withClock, withWine } from './lib/fake-wine.js';
import { saying } from './lib/said.js';

const SOURCE = 'F() {\n\treturn 7\n}\n';
const PLAY = `const env = (name) => unix(process.env['ERGOPTI_MUTATION_' + name]);
const steps = (...lines) => fs.appendFileSync(env('STEPS'), lines.map((line) => line + '\\n').join(''));
`;
const LISTED = [
	{ file: 'unit/Quick.ahk', name: 'unit/apps/Quick.ahk', test: 'Quick one', ms: 100 },
	{ file: 'unit/slow.ahk', name: 'unit/slow.ahk', test: 'slow', ms: 3000, tries: 1 },
	{ file: 'unit/slow.ahk', name: 'unit/slow.ahk', test: 'long', ms: 3001, tries: 0 }
];
const PLAN = [
	{ number: 1, place: 4, tests: [0, 2] },
	{ number: 3, place: 5, tests: [1] }
];

/** Launches one process that plays some lines, and gives what came of it. */
const launched = (play, { listed = LISTED, plan = PLAN, budget, mended = [], during } = {}) =>
	withWine(PLAY + play, async (session, folder) => {
		const suite = 'tests';
		fs.mkdirSync(path.join(folder, suite));
		const written = [];
		const batches = new BatchJudge({
			session,
			roots: [folder],
			suite,
			budget,
			runner: { write: (files) => `; ${files}\nRunTests()\n` },
			tree: {
				write: (worker, files, text) => written.push([worker, files, text]),
				mend: () => mended
			}
		});
		during?.(folder);
		const mutant = { file: 'f.ahk', source: SOURCE, paths: ['f.ahk', 'mount/f.ahk'] };
		const learned = [];
		const { lines, value } = await saying(() =>
			batches.launch(0, mutant, 'WOVEN', listed, plan, (...told) => learned.push(told))
		);
		assert.deepEqual(written, [
			[0, mutant.paths, 'WOVEN'],
			[0, mutant.paths, SOURCE]
		]);
		assert.deepEqual(fs.readdirSync(path.join(folder, suite)), [], 'the runner is gone');
		assert.ok(!fs.existsSync(path.join(folder, 'mutation_told.ahk')));
		assert.deepEqual(fs.readdirSync(session.root), [], 'nothing is left in the session');
		const { output } = value;
		return { ...value, learned, lines, seen: output.startsWith('{') ? JSON.parse(output) : output };
	});

const LOOK = `console.log(JSON.stringify({
	tests: text(env('TESTS')), plan: text(env('PLAN')), budget: process.env.ERGOPTI_MUTATION_BUDGET,
	told: text(env('TOLD')), runner: text(runner), at: runner,
	inside: [env('STEPS'), process.env.ERGOPTI_AHK_RESULTS_FILE].map((file) =>
		path.relative(path.join(process.cwd(), '..', 'session'), unix(file)).split('/').length)
}));`;

test('a process gets its tests with their pace and tries, and its mutants', { skip }, async () => {
	const { seen } = await launched(LOOK);
	assert.equal(
		seen.tests,
		'2\t1\tunit/apps/quick.ahk\tQuick one\n1\t2\tunit/slow.ahk\tslow\n0\t3\tunit/slow.ahk\tlong\n'
	);
	assert.equal(seen.plan, '1\t4\t1,3\n3\t5\t2\n');
	assert.equal(seen.told, 'class MutationTold {\n\tstatic Mutant := 0, Log := ""\n}\n');
	assert.equal(seen.budget, '0');
	assert.deepEqual(seen.inside, [2, 2], 'each writes in a folder of the session');
	assert.equal(seen.at, 'mutation_batch_0.ahk');
	assert.match(seen.runner, /^; unit\/Quick\.ahk,unit\/slow\.ahk\nMutationJudge\(\)\n/);
	assert.equal((await launched(LOOK, { budget: 5000 })).seen.budget, '5000');
	const alone = await launched(LOOK, { plan: PLAN.slice(0, 1) });
	assert.match(alone.seen.runner, /\nMutationJudge\(\)\n/);
	assert.match((await launched(LOOK, { plan: [] })).seen.runner, /\nMutationProbe\(\)\n/);
});

test('each test tried is told once, as soon as it is written', { skip }, async () => {
	const { learned, states, end } = await launched(
		`steps('ready', 'tried\\t1\\t3-5');
		setTimeout(() => steps('tried\\t2\\tany', '1\\tkilled\\t1\\ttest', 'done'), 200);`
	);
	assert.deepEqual(learned, [
		[0, '3-5'],
		[1, 'any']
	]);
	assert.deepEqual([...states], [[1, 'killed']]);
	assert.equal(end, undefined);
});

test(
	'a script AutoHotkey refuses gives the line, one that started does not',
	{ skip },
	async () => {
		const refusal = `console.log('Z:\\\\f.ahk (41) : ==> Missing operand.');`;
		assert.equal((await launched(refusal)).refusedLine, 41);
		assert.equal((await launched(`steps('ready'); ${refusal}`)).refusedLine, null);
	}
);

test('a process silent for too long is ended, one that writes goes on', { skip }, () =>
	withClock(async (clock) => {
		// 5 s, and three times the four runs of its quick tests.
		const quick = 5000 + 3 * 4 * 100;
		const silence = `steps('ready'); wait();
			setTimeout(() => steps('1\\tstarted'), 300);`;
		const during = (folder) => {
			setTimeout(() => (clock.ms += quick), 200);
			setTimeout(() => (clock.ms += quick + 1), 700);
			return folder;
		};
		const { ready, stopped, states } = await launched(silence, { during });
		assert.deepEqual([ready, stopped, states.size], [true, 1, 0]);
	})
);

test('a test of 100 ms is among the quick ones', () => {
	const running = { ready: true, trying: null, running: null };
	assert.equal(limitAfter(running, [{ ms: 100 }, { ms: 101 }]), 6200);
});

test('the files a mutant changed are put back and said', { skip }, async () => {
	assert.deepEqual((await launched('')).lines, []);
	const { lines } = await launched('', { mended: ['one.ahk', 'two.ahk'] });
	assert.deepEqual(lines, [
		'  windows: mutants of f.ahk changed 2 driver files, put back: one.ahk'
	]);
});

test('one file put back is said too', { skip }, async () => {
	const { lines } = await launched('', { mended: ['one.ahk'] });
	assert.deepEqual(lines, [
		'  windows: mutants of f.ahk changed 1 driver files, put back: one.ahk'
	]);
});

test('a runner the mutant deleted is no fault', { skip }, async () => {
	const { states } = await launched(`fs.rmSync(runner); steps('ready', '1\\tsurvived');`);
	assert.deepEqual([...states], [[1, 'survived']]);
});
