// tools/test/mutation/tools/structure/run-phase2-steps.test.js

/**
 * ==============================================================================
 * MODULE: One Step, Its Follow-Ups, One Commit
 * DESCRIPTION:
 * The runner applies the steps in order. Each one is followed by the same
 * repairs, proven by the same gates and committed alone.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { PINS_HOLD, plantRunner } from '../lib/structure-runner.cjs';
import { STRUCTURE } from '../lib/structure-tree.cjs';

const GO = '(go)';
const RISE = ['--update-baseline', '--allow-rise', GO];

test('a step runs its follow-ups in order, then its gates, then one commit', (t) => {
	const repo = plantRunner(t, {
		repin: [{}, { out: '[repin] 3 file(s) re-pinned.\n' }, { out: PINS_HOLD }]
	});
	const gate = "node stand-in.cjs gate 'a b'";
	const run = repo.start(['--from', 'one', '--to', 'one', '--gate', gate]);
	assert.equal(run.status, 0, run.stderr);
	const [head] = repo.git('rev-parse', 'HEAD').split('\n');
	assert.equal(
		run.stdout,
		`[phase2] one …\n[phase2] one: ${head} — S01 one: 1 move(s)\n[phase2] 1 step(s) done.\n`
	);
	const kept = (name) => path.join(repo.root, '.git', `ergopti-structure-${name}.json`);
	const pins = [
		...['repin', '--moves', kept('moves'), '--derived-before', kept('derived')],
		...['--requalify-out', kept('requalify'), '--history', kept('pin-history'), GO]
	];
	assert.deepEqual(repo.calls(), [
		['list', '--list', GO],
		['list', '--list', GO],
		['gen', 'run', '--silent', GO],
		['codegen', 'run', '--silent', GO],
		['repin', '--derive-out', kept('derived'), GO],
		['apply', 'one', '--apply', `--moves-out=${kept('moves')}`, GO],
		['lint', '--fix-banners', '--warn-only', GO],
		['format', '--write', GO],
		pins,
		['gen', 'run', '--silent', GO],
		['codegen', 'run', '--silent', GO],
		pins,
		['bounds', ...RISE],
		['parity', ...RISE],
		['literals', ...RISE],
		['format', '--check', GO],
		['lint', '--fail-on-violations', GO],
		['gate', 'a b', GO]
	]);
	assert.equal(
		repo.git('log', '-1', '--format=%B').trim(),
		'refactor(structure): move one into its feature folder\n\nS01 one: 1 move(s)'
	);
	assert.ok(repo.has('one/new') && repo.has('two/old'));
	assert.equal(repo.git('status', '--porcelain'), '');
});

test('the receipt of a step says what ran, how long and what came out of it', (t) => {
	const repo = plantRunner(t);
	const gate = "node stand-in.cjs gate 'a b'";
	assert.equal(repo.start(['--from', 'one', '--to', 'one', '--gate', gate]).status, 0);
	const [head] = repo.git('rev-parse', 'HEAD').split('\n');
	const [receipt] = repo.receipts();
	const labels = (list) => list.map(({ label, status }) => [label, status]);
	assert.deepEqual(labels(receipt.actions), [
		['apply', 0],
		['banners', 0],
		['format', 0],
		['repin', 0],
		['gen', 0],
		['codegen', 0],
		['repin', 0],
		['folder bounds', 0],
		['tree parity', 0],
		['shared literals', 0],
		['commit', 0]
	]);
	assert.deepEqual(labels(receipt.gates), [
		['format check', 0],
		['convention lint', 0],
		[gate, 0]
	]);
	assert.equal(receipt.gates[2].command, gate);
	assert.equal(
		receipt.gates[1].command.split(' ').slice(1).join(' '),
		`${repoPaths.rel('tools.lint', 'lint-conventions.js')} --fail-on-violations`
	);
	const { key, summary, commit, followUps, boundsRaised, requalified } = receipt;
	assert.deepEqual(
		{ key, summary, commit, followUps, boundsRaised, requalified },
		{
			key: 'one',
			summary: 'S01 one: 1 move(s)',
			commit: head,
			followUps: [],
			boundsRaised: [],
			requalified: []
		}
	);
	assert.deepEqual([receipt.baseGenerators, receipt.baseCodegenAborted], [[], null]);
	const saved = `${JSON.stringify(repo.receipts(), null, '\t')}\n`;
	assert.equal(repo.read('.git/receipt.json'), saved, 'one field a line');
	for (const time of [receipt.started, receipt.finished])
		assert.ok(!Number.isNaN(Date.parse(time)));
	for (const { seconds, tail } of receipt.actions) {
		assert.ok(seconds >= 0 && seconds < 60, String(seconds));
		assert.equal(typeof tail, 'string');
	}
	assert.ok(
		receipt.actions.every((action) => !('output' in action)),
		'only the end is kept'
	);
});

test('without a range every step left runs, each on the tree of the one before', (t) => {
	const repo = plantRunner(t, { apply: [{ out: 'S01 a\n' }, { out: 'no summary\n' }, {}] });
	const run = repo.start();
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(repo.subjects().slice(0, 3), [
		'refactor(structure): move three into its feature folder',
		'refactor(structure): move two into its feature folder',
		'refactor(structure): move one into its feature folder'
	]);
	assert.deepEqual(
		repo.receipts().map(({ key, summary }) => [key, summary]),
		[
			['one', 'S01 a'],
			['two', ''],
			['three', '']
		]
	);
	assert.match(run.stdout, /\[phase2\] 3 step\(s\) done\.\n$/);
});

test('a range may start or stop in the middle, and an unknown step is refused', (t) => {
	const repo = plantRunner(t);
	assert.equal(repo.start(['--from', 'three', '--no-commit']).status, 0);
	assert.deepEqual(
		repo.receipts().map(({ key, commit }) => [key, commit]),
		[['three', undefined]]
	);
	assert.match(repo.git('status', '--porcelain'), /^R {2}three\/old -> three\/new$/m);
	assert.doesNotMatch(repo.git('log', '-1', '--format=%s'), /refactor/);
	repo.commit('by hand');
	for (const range of [
		['--from', 'zzz'],
		['--to', 'zzz']
	]) {
		const run = repo.start(range);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /unknown step: zzz; run apply-step\.cjs --list/);
	}
	assert.equal(repo.start(['--to', 'one']).status, 0);
	assert.deepEqual(
		repo.receipts().map(({ key }) => key),
		['one']
	);
});

test('a step an earlier one emptied is skipped', (t) => {
	const repo = plantRunner(t, {
		apply: [{ out: 'S01\n' }],
		// The first step also takes the file of the second.
		repin: [{}, { out: PINS_HOLD }]
	});
	repo.write('one/old', '1\n');
	const apply = `${STRUCTURE}/apply-step.cjs`;
	repo.write(
		apply,
		repo
			.read(apply)
			.replace(
				"key + '/new']);",
				"key + '/new']);\n\t\tif (key === 'one') execFileSync('git', ['rm', '-q', 'two/old']);"
			)
	);
	repo.commit('greedy step');
	const run = repo.start(['--to', 'two']);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(repo.receipts().at(-1), { key: 'two', skipped: 'no moves left' });
	assert.match(run.stdout, /2 step\(s\) done/);
	assert.doesNotMatch(run.stdout, /two …/);
});
