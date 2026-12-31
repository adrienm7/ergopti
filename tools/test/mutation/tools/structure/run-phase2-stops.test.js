// tools/test/mutation/tools/structure/run-phase2-stops.test.js

/**
 * ==============================================================================
 * MODULE: What Stops The Step Runner
 * DESCRIPTION:
 * Without the go nothing runs, and whatever fails stops the run where it is,
 * with a receipt that says why and nothing committed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { plantRunner, stopsAtOne } from '../lib/structure-runner.cjs';

test('without the go, or on a changed tree, nothing runs', (t) => {
	const repo = plantRunner(t);
	for (const phase of ['', '1']) {
		const run = repo.start([], { ERGOPTI_STRUCTURE_PHASE: phase });
		assert.equal(run.status, 1);
		assert.match(
			run.stderr,
			/refusing: phase 2 of the structure plan needs ERGOPTI_STRUCTURE_PHASE=2/
		);
	}
	repo.write('stray.txt', 'x\n');
	const run = repo.start();
	assert.equal(run.status, 1);
	assert.match(run.stderr, /refusing: the tree has local changes/);
	assert.deepEqual(repo.calls(), []);
});

for (const [title, answers, message] of [
	[
		'a generator that writes before the step',
		{ gen: [{ writes: { 'made.txt': 'x\n' } }] },
		/npm run gen changes the tree before the step/
	],
	[
		'a domain build that writes before the step',
		{ codegen: [{ writes: { 'new.txt': 'x\n' } }] },
		/npm run codegen changes the tree before the step/
	],
	['the derived pins', { repin: [{ status: 1, err: 'lost pin' }] }, /one: derived pins:\nlost pin/],
	['the step itself', { apply: [{ status: 2, err: 'refused' }] }, /one: apply failed:\nrefused/],
	['the banners', { lint: [{ status: 1, out: 'bad' }] }, /one: banners failed:\nbad/],
	['the formatter', { format: [{ status: 1 }] }, /one: format failed:/],
	['the pins', { repin: [{}, { status: 1 }] }, /one: repin failed:/],
	['the folder bounds', { bounds: [{ status: 1 }] }, /one: folder bounds failed:/],
	['the tree parity', { parity: [{ status: 1 }] }, /one: tree parity failed:/],
	['the literal inventory', { literals: [{ status: 1 }] }, /one: shared literals failed:/]
])
	test(`${title} failing stops the run`, (t) => void stopsAtOne(t, answers, message));

test('a step list that cannot be read stops the run', (t) => {
	const repo = plantRunner(t, { list: [{ status: 1, err: 'no list' }] });
	const run = repo.start();
	assert.equal(run.status, 1);
	assert.match(run.stderr, /apply-step --list failed:\n(?:S0.*\n)+no list/);
});

test('a red gate stops the step, staged and not committed, and every gate is reported', (t) => {
	const { repo, receipt } = stopsAtOne(
		t,
		{ format: [{}, { status: 1 }], lint: [{}, { status: 1 }] },
		/one: 3 gate\(s\) red: format check, convention lint, node -e "process\.exit\(4\)"/,
		['--gate', 'node -e "process.exit(4)"', '--gate', 'node -e 0']
	);
	assert.deepEqual(
		receipt.gates.map(({ status }) => status),
		[1, 1, 4, 0]
	);
	assert.match(repo.git('status', '--porcelain'), /^R {2}one\/old -> one\/new$/m);
});
