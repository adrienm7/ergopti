// tools/test/mutation/tools/structure/run-phase2-settling.test.js

/**
 * ==============================================================================
 * MODULE: What The Follow-Ups Of A Step Leave Behind
 * DESCRIPTION:
 * Pins and generators run until they agree, what they wrote joins the commit of
 * the step, and what the host alone refuses is no fault of the step.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { matching } from '../../../../lib/path_pattern.cjs';
import { PINS_HOLD, plantRunner, stopsAtOne } from '../lib/structure-runner.cjs';

test('pins and generators that never agree stop the step after three rounds', (t) => {
	const { repo } = stopsAtOne(
		t,
		{ repin: [{}, { out: '[repin] 10 file(s) re-pinned.\n' }] },
		/one: pins and generators do not settle/
	);
	const count = (name) => repo.calls().filter(([called]) => called === name).length;
	assert.deepEqual([count('repin'), count('gen'), count('codegen')], [5, 4, 4]);
});

test('the generators run after the first round even when no pin moved', (t) => {
	const repo = plantRunner(t);
	repo.start(['--to', 'one']);
	assert.equal(repo.calls().filter(([name]) => name === 'gen').length, 2);
});

test('what the follow-ups wrote is part of the commit, and a raised bound is named in it', (t) => {
	const from = 'a'.repeat(64);
	const to = 'b'.repeat(64);
	const record = { file: 'frame', from, to, oldPath: 'p', newPath: 'q' };
	const repo = plantRunner(t, {
		codegen: [{}, { writes: { 'made.txt': 'made again\n' } }],
		repin: [{}, {}, { out: PINS_HOLD, options: { '--requalify-out': [record] } }],
		bounds: [{ out: 'x\n[RISE] linux/ai: 21', writes: { 'one/new': '1b\n' } }],
		parity: [{ out: '[RISE] union: 9\nnot [RISE] this\n' }],
		literals: [{ out: '[RISE] pairs: 3\n' }]
	});
	const run = repo.start(['--to', 'one']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		repo.git('log', '-1', '--format=%B').trim(),
		[
			'refactor(structure): move one into its feature folder',
			'',
			'S01 one: 1 move(s)',
			'',
			'Bounds raised by this step (Rule B, falling again as later steps',
			'fill the new feature folders):',
			'- linux/ai: 21',
			'- union: 9',
			'- pairs: 3',
			'',
			'Requalification of the immutable Windows cohort receipts (to confirm',
			'on the real Windows PC):',
			`- frame: ${from} -> ${to} (p -> q)`
		].join('\n')
	);
	const [receipt] = repo.receipts();
	assert.deepEqual(receipt.boundsRaised, ['linux/ai: 21', 'union: 9', 'pairs: 3']);
	assert.deepEqual(receipt.requalified, [record]);
	assert.deepEqual(receipt.followUps, ['made.txt']);
	assert.equal(repo.git('show', 'HEAD:made.txt'), 'made again\n');
	assert.equal(repo.git('show', 'HEAD:one/new'), '1b\n');
	assert.equal(repo.git('status', '--porcelain'), '');
});

test('what an earlier run left in the Git folder is not taken for this step', (t) => {
	const repo = plantRunner(t);
	repo.write('.git/ergopti-structure-requalify.json', '[{"file":"old"}]');
	repo.write('.git/ergopti-structure-pin-history.json', '{"old":[]}');
	assert.equal(repo.start(['--to', 'one']).status, 0);
	assert.deepEqual(repo.receipts()[0].requalified, []);
	assert.ok(!repo.has('.git/ergopti-structure-pin-history.json'));
	assert.doesNotMatch(repo.git('log', '-1', '--format=%B'), /Requalification/);
});

test('what the host alone refuses before the step is no fault of the step', (t) => {
	const failed = { status: 1, out: '  FAILED  codegen/b.cjs\n  FAILED  codegen/a.cjs\n' };
	const aborted = { status: 1, out: 'x\n  Pipeline aborted after failed step: build:linux \n' };
	const repo = plantRunner(t, { gen: [failed], codegen: [aborted] });
	const run = repo.start(['--to', 'one']);
	assert.equal(run.status, 0, run.stderr);
	const [receipt] = repo.receipts();
	assert.deepEqual(receipt.baseGenerators, ['codegen/a.cjs', 'codegen/b.cjs']);
	assert.equal(receipt.baseCodegenAborted, 'build:linux');
	const codegen = receipt.actions.filter(({ label }) => label.startsWith('codegen'));
	assert.deepEqual(
		codegen.map(({ status, hostAborted }) => [status, hostAborted]),
		[[0, 'build:linux']]
	);
	assert.deepEqual(
		receipt.actions.find(({ label }) => label === 'gen').failed,
		receipt.baseGenerators
	);
});

test('without a receipt file nothing is written, and a failure still says why', (t) => {
	const repo = plantRunner(t, { apply: [{ status: 1, err: 'no' }] });
	const run = repo.run('run-phase2.cjs', ['--to', 'one'], {
		ERGOPTI_STRUCTURE_PHASE: '2',
		PATH: repo.PATH
	});
	assert.equal(run.status, 1);
	assert.match(run.stderr, /one: apply failed:\nno/);
	assert.ok(!repo.has('.git/receipt.json'));
});

test('a receipt keeps the last forty lines of a command, both outputs', (t) => {
	const lines = Array.from({ length: 50 }, (_, i) => `line ${i}`).join('\n');
	const repo = plantRunner(t, { apply: [{ out: `${lines}\n`, err: 'the end' }] });
	repo.start(['--to', 'one']);
	const { tail, command } = repo.receipts()[0].actions[0];
	assert.deepEqual(tail.split('\n'), [...lines.split('\n').slice(-39), 'the end']);
	assert.match(
		command,
		matching`^\S+node\S* {tools}/audit/structure/apply-step\.cjs one --apply --moves-out=`
	);
});

test('a command that cannot start or is killed counts as a failure', (t) => {
	const repo = plantRunner(t);
	const run = repo.start(['--to', 'one', '--gate', 'kill -9 $$']);
	assert.equal(run.status, 1);
	assert.equal(repo.receipts()[0].gates.at(-1).status, -1);
});

test('a generator that still writes an old path is stopped by the file it leaves', (t) => {
	stopsAtOne(
		t,
		{ codegen: [{}, { writes: { 'left behind.txt': 'x\n' } }] },
		/one: the step left 1 new untracked file\(s\), e\.g\. left behind\.txt: a generator/
	);
});

test('a domain build that passed before the step stopped nowhere, whatever it printed', (t) => {
	const printed = 'Pipeline aborted after failed step: linux\n';
	const repo = plantRunner(t, { codegen: [{ out: printed }] });
	assert.equal(repo.start(['--to', 'one']).status, 0);
	assert.equal(repo.receipts()[0].baseCodegenAborted, null);
});
