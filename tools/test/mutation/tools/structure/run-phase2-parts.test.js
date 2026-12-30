// tools/test/mutation/tools/structure/run-phase2-parts.test.js

/**
 * ==============================================================================
 * MODULE: The Parts Of The Step Runner
 * DESCRIPTION:
 * The command line, the reading of the generators' lists and the domain build
 * that is repeated once on the staged tree.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import {
	failedGenerators,
	inSeconds,
	needsShell,
	parseArgs,
	run,
	runGenerators,
	settleCodegen
} from '../../../../audit/structure/run-phase2.cjs';

test('the command line is read option by option', () => {
	const none = { gates: [], from: null, to: null, receipt: null, commit: true };
	assert.deepEqual(parseArgs([]), none);
	assert.deepEqual(
		parseArgs([
			'--from',
			'a',
			'--to',
			'b',
			'--gate',
			'x y',
			'--gate',
			'z',
			'--receipt',
			'r',
			'--no-commit'
		]),
		{ gates: ['x y', 'z'], from: 'a', to: 'b', receipt: 'r', commit: false }
	);
	assert.throws(() => parseArgs(['a']), /unknown argument a/);
});

test('a command that does not exist is a failure without a word', () => {
	const { status, tail, output } = run('no-such-command', ['x'], { full: true });
	assert.deepEqual([status, tail, output], [-1, '', '']);
});

test('npm alone needs a shell, on Windows alone', () => {
	assert.deepEqual(
		[needsShell('npm', 'win32'), needsShell('git', 'win32'), needsShell('npm', 'linux')],
		[true, false, false]
	);
	assert.equal(needsShell('npm'), process.platform === 'win32');
});

test('a duration is given to the tenth of a second', () => {
	assert.deepEqual([0, 49, 50, 1234, 100000].map(inSeconds), [0, 0, 0.1, 1.2, 100]);
});

test('the failed generators are read from a colored list', () => {
	const output =
		'\x1b[1;31mFAILED\x1b[0m  b.cjs\n  \x1b[31mFAILED\x1b[0m a.cjs why\n  ok c.cjs\nnot FAILED d.cjs\n';
	assert.deepEqual(failedGenerators(output), ['a.cjs', 'b.cjs']);
});

/** Runs the generators of a step with a planned answer. */
function generators(output, status, before = []) {
	const receipt = { actions: [] };
	let error = null;
	try {
		runGenerators('one', receipt, before, { gen: () => ({ output, status, tail: 'end' }) });
	} catch (thrown) {
		error = thrown;
	}
	return { receipt, error };
}

test('a generator the step broke is named, with the receipt so far', () => {
	const { receipt, error } = generators('FAILED a\nFAILED b\nFAILED c\n', 1, ['b']);
	assert.equal(error.message, 'one: the step broke generator(s) a, c:\nend');
	assert.equal(error.receipt, receipt);
	assert.deepEqual(receipt.actions, [
		{ label: 'gen', status: 1, tail: 'end', failed: ['a', 'b', 'c'] }
	]);
	const crash = generators('crash', 1);
	assert.equal(crash.error.message, 'one: npm run gen failed:\nend');
	assert.equal(crash.error.receipt, crash.receipt);
	assert.equal(generators('FAILED b\n', 1, ['b']).error, null);
	assert.equal(generators('', 0).error, null);
});

/** Settles the domain build with planned runs and planned changes. */
function settle(runs, changes, hostAborted) {
	const receipt = { actions: [] };
	const staged = [];
	let error = null;
	try {
		settleCodegen('one', receipt, {
			codegen: () => ({ tail: 'end', ...runs.shift() }),
			unstaged: () => ({ changed: [], added: [], ...changes.shift() }),
			stage: (paths) => staged.push(paths),
			hostAborted
		});
	} catch (thrown) {
		error = thrown;
	}
	return { receipt, staged, error };
}

test('a build that drifts is repeated once on the staged tree', () => {
	const drift = settle([{ status: 1 }, { status: 0 }], [{ changed: ['a'] }, {}]);
	assert.equal(drift.error, null);
	assert.deepEqual(drift.staged, [['a']]);
	assert.deepEqual(drift.receipt.followUps, ['a']);
	assert.deepEqual(drift.receipt.actions, [
		{ label: 'codegen', tail: 'end', status: 1 },
		{ label: 'codegen (after staging)', tail: 'end', status: 0 }
	]);
	const clean = settle([{ status: 0 }], [{}]);
	assert.deepEqual([clean.staged, clean.receipt.actions.length], [[], 1], 'nothing to stage');
});

test('a build that does not settle stops the step', () => {
	for (const [runs, left] of [
		[[{ status: 1 }, { status: 1 }], {}],
		[[{ status: 1 }, { status: 0 }], { changed: ['b'] }],
		[[{ status: 1 }, { status: 0 }], { added: ['c'] }]
	]) {
		const { error, receipt, staged } = settle(runs, [{}, left]);
		assert.equal(error.message, 'one: codegen does not settle:\nend');
		assert.equal(error.receipt, receipt);
		assert.deepEqual(staged, left.changed ? [['b']] : []);
	}
});

test('a new file means something still writes an old path: the first five are named', () => {
	const added = ['a', 'b', 'c', 'd', 'e', 'f'];
	const { error, receipt } = settle([{ status: 0 }], [{ added }]);
	assert.equal(
		error.message,
		'one: the step left 6 new untracked file(s), e.g. a, b, c, d, e: ' +
			'a generator or a fixture still writes an old path'
	);
	assert.equal(error.receipt, receipt);
});

test('only the stop the host already made counts as a pass', () => {
	const aborted = (step) => ({
		status: 1,
		output: `Pipeline aborted after failed step: ${step}\nmore`
	});
	const same = settle([aborted('linux')], [{}], 'linux');
	assert.deepEqual(same.receipt.actions, [
		{ label: 'codegen', tail: 'end', status: 0, hostAborted: 'linux' }
	]);
	assert.ok(settle([aborted('menu'), aborted('menu')], [{}, {}], 'linux').error);
	assert.ok(settle([aborted('menu'), aborted('menu')], [{}, {}]).error);
	assert.ok(settle([{ status: 1 }, { status: 1 }], [{}, {}], null).error);
	// A build that passed is a pass, whatever its log holds.
	const passed = settle([{ ...aborted('linux'), status: 0 }], [{}], 'linux');
	assert.equal(passed.receipt.actions[0].hostAborted, undefined);
});
