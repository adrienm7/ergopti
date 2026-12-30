// tools/test/mutation/tools/test_runners/ahk_parallel_run.test.js

/**
 * ==============================================================================
 * MODULE: The Parallel Windows Runner, From Its Command
 * DESCRIPTION:
 * Runs the command on a small suite: what each process is given, what the ledger
 * keeps between two runs, which tests run alone, and what stops a run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { ALONE_FILE, SHARED_FILE, parallelSuite } from './lib/parallel_suite.js';

const named = (name, does, more = {}) => ({ name, file: SHARED_FILE, does, ...more });
const HEAD = execFileSync('git', ['rev-parse', 'HEAD'], {
	cwd: import.meta.dirname,
	encoding: 'utf8'
}).trim();

test('a run keeps each result, says its counts and cleans after itself', (t) => {
	const suite = parallelSuite(t, {
		tests: [named('good', 'pass', { ms: 40 }), named('bad', 'fail'), named('absent', 'skip')]
	});
	const { status, stdout } = suite.run('--workers=1');
	assert.equal(status, 1);
	const { version, commit, plan, entries } = suite.ledger();
	assert.deepEqual([version, commit], [1, HEAD]);
	assert.deepEqual(plan, { good: SHARED_FILE, bad: SHARED_FILE, absent: SHARED_FILE });
	assert.deepEqual(entries, {
		good: { status: 'ok', detail: '', ms: 40 },
		bad: { status: 'not ok', detail: '— it broke', ms: 10 },
		absent: { status: 'skip', detail: '# SKIP NOT EXECUTED: x', ms: 10 }
	});
	assert.match(stdout, /^Plan 3, left 3: 3 on 1 worker\(s\), then 0 exclusive; run dir .*run\.$/m);
	assert.match(stdout, /^w1: 3\/3 in \d+\.\d min; ok 1, skip 1, not ok 1, of 3$/m);
	assert.match(stdout, /^Shared phase 0\.\d min, exclusive phase 0\.\d min\.$/m);
	assert.match(stdout, /^not ok - bad — it broke$/m);
	assert.match(stdout, /^2\/3 green\. Ledger: .*ledger\.json$/m);
	assert.match(stdout, /^3 timed tests, 0\.0 CPU-minutes of test time, median 10\.0 ms\.$/m);
	const run = path.join(suite.folder, 'run');
	assert.deepEqual(fs.readdirSync(run).sort(), ['durations.json', 'ledger.json', 'plan.tsv']);
	const kept = JSON.parse(fs.readFileSync(path.join(run, 'durations.json'), 'utf8'));
	assert.deepEqual(kept, { good: 40, bad: 10, absent: 10 });
	const [{ temp }] = suite.runs();
	assert.ok(path.basename(temp).startsWith('ergopti-ahk-w1-'));
	assert.equal(path.dirname(temp), os.tmpdir());
	assert.ok(!fs.existsSync(temp), 'the temporary folder of a process goes with it');
});

test('the lock is asked for in the name of this run', (t) => {
	const suite = parallelSuite(t, { tests: [named('one')] });
	suite.run('--only=ONE');
	const { pid, checkout, commit, started, only } = suite.holder();
	assert.ok(Number.isInteger(pid));
	assert.equal(checkout, path.resolve(import.meta.dirname, '../../../../..'));
	assert.deepEqual([commit, only], [HEAD, 'ONE']);
	assert.ok(Math.abs(Date.parse(started) - Date.now()) < 60000);
});

test('a second run only runs what has no result', (t) => {
	const suite = parallelSuite(t, { tests: [named('one'), named('two')] });
	assert.equal(suite.run('--only=one').status, 0);
	const { status, stdout } = suite.run();
	assert.equal(status, 0);
	assert.match(stdout, /^Plan 2, left 1: /m);
	assert.match(stdout, /^2\/2 green/m);
	assert.deepEqual(
		suite.runs().map(({ listed }) => listed),
		[['one'], ['two']]
	);
	assert.match(suite.run('--fresh').stdout, /^Plan 2, left 2: /m);
});

test('a failure stays red until it is rerun, alone', (t) => {
	const lasts = 200;
	const tests = [
		named('one'),
		named('two', 'fail beside others', { lasts }),
		named('three', 'fail', { lasts })
	];
	const suite = parallelSuite(t, { tests });
	assert.equal(suite.run('--workers=1').status, 1);
	assert.equal(suite.run().status, 1, 'a kept failure is told again');
	const { status, stdout } = suite.run('--rerun-failures');
	assert.equal(status, 1);
	assert.match(stdout, /^Rerunning 2 failure\(s\) alone\.$/m);
	assert.match(stdout, /^1\/2 green/m);
	assert.deepEqual(
		suite.runs().map(({ listed }) => listed),
		[['one', 'two', 'three'], ['two'], ['three']]
	);
	const ended = suite.ends();
	assert.deepEqual(ended.slice(-4), ['start', 'end', 'start', 'end'], 'one process at a time');
	assert.equal(suite.ledger().entries.two.status, 'ok');
	const one = suite.run('--rerun-failures', '--only=one');
	assert.deepEqual([one.status, /^0\/0 green/m.test(one.stdout)], [0, true], 'none of them failed');
});

test('a ledger of another commit or version is refused, unless knowingly kept', (t) => {
	const suite = parallelSuite(t, { tests: [named('one'), named('two')] });
	suite.run('--only=one');
	const file = path.join(suite.folder, 'run', 'ledger.json');
	const write = (more) => fs.writeFileSync(file, JSON.stringify({ ...suite.ledger(), ...more }));
	write({ commit: 'older' });
	const stale = suite.run();
	assert.equal(stale.status, 2);
	assert.equal(
		stale.stderr,
		`The ledger belongs to older, HEAD is ${HEAD}: use --fresh, or --accept-stale to keep its results.\n`
	);
	assert.match(suite.run('--accept-stale').stdout, /^Plan 2, left 1: /m);
	assert.equal(suite.ledger().commit, HEAD);
	write({ version: 0 });
	assert.match(suite.run().stderr, /^Unknown ledger version in .*; rerun with --fresh\.$/m);
	assert.equal(suite.run('--fresh').status, 0);
});

test('a test that needs the session runs once every other worker has ended', (t) => {
	const suite = parallelSuite(t, {
		tests: [{ name: 'clipboard', file: ALONE_FILE }, named('one'), named('two')]
	});
	const { stdout } = suite.run('--workers=2', '--chunk-seconds=1');
	assert.match(stdout, /^Plan 3, left 3: 2 on 2 worker\(s\), then 1 exclusive/m);
	const listed = suite.runs().map((run) => run.listed);
	assert.deepEqual(listed.at(-1), ['clipboard']);
	assert.deepEqual(listed.slice(0, -1).flat().sort(), ['one', 'two']);
	const kept = fs.readdirSync(path.join(suite.folder, 'run'));
	assert.ok(!kept.some((name) => name.startsWith('w')), 'no worker leaves its folder');
});

test('the tests that need the session run one process at a time, sized for one worker', (t) => {
	const tests = ['a', 'b', 'c', 'd'].map((name) => ({
		...{ name, file: ALONE_FILE, ms: 40000 },
		lasts: 200
	}));
	const suite = parallelSuite(t, { tests });
	suite.run('--workers=2');
	suite.run('--workers=2', '--fresh');
	assert.deepEqual(
		suite.runs().map(({ listed }) => listed),
		[['a', 'b', 'c', 'd'], ['a', 'b'], ['c'], ['d']],
		'half of what is left, for one worker'
	);
	assert.deepEqual(suite.ends(), Array(4).fill(['start', 'end']).flat());
});

test('the time a test took last time sizes the processes', (t) => {
	const tests = ['a', 'b', 'c'].map((name) => named(name, 'pass', { ms: 40000 }));
	const suite = parallelSuite(t, { tests });
	suite.run('--workers=1', '--chunk-seconds=60');
	suite.run('--workers=1', '--chunk-seconds=60', '--fresh');
	assert.deepEqual(
		suite.runs().map(({ listed }) => listed),
		[['a', 'b', 'c'], ['a'], ['b'], ['c']]
	);
});

test('a suite whose processes print nothing stops after eight of them', (t) => {
	const tests = Array.from({ length: 12 }, (_, at) => named(`t${at}`, 'die'));
	const suite = parallelSuite(t, { tests });
	const { status, stderr } = suite.run('--workers=1');
	assert.equal(status, 2);
	assert.equal(stderr, 'Stopped: 8 processes in a row produced no result.\n');
	assert.equal(suite.runs().length, 8);
});

test('a process that answers starts the count of silent ones again', (t) => {
	const tests = Array.from({ length: 14 }, (_, at) => named(`t${at}`, at === 4 ? 'pass' : 'die'));
	const suite = parallelSuite(t, { tests });
	const { status, stdout } = suite.run('--workers=1');
	assert.equal(status, 1);
	assert.match(stdout, /^1\/14 green/m);
	const file = path.join(suite.folder, 'run', 'durations.json');
	assert.deepEqual(
		JSON.parse(fs.readFileSync(file, 'utf8')),
		{ t4: 10 },
		'a test that died has no time to size the next run'
	);
});

test('a report reads the ledger and runs nothing', (t) => {
	const suite = parallelSuite(t, {
		tests: [named('slow', 'pass', { ms: 4000 }), named('fast'), named('mid', 'pass', { ms: 90 })]
	});
	assert.match(suite.run('--report').stderr, /^No ledger at .*ledger\.json\.$/m);
	suite.run('--workers=1');
	const { status, stdout } = suite.run('--report=2');
	assert.equal(status, 0);
	assert.equal(
		stdout,
		[
			'3 timed tests, 0.1 CPU-minutes of test time, median 90.0 ms.',
			'',
			'Slowest tests (s):',
			'     4.0  slow',
			'     0.1  mid',
			'',
			'Slowest files (s):',
			`     4.1  ${SHARED_FILE}\n`
		].join('\n')
	);
	assert.equal(suite.runs().length, 1);
});

test('the suite is refused where AutoHotkey does not run', (t) => {
	const suite = parallelSuite(t, { tests: [named('one')] });
	const script = path.resolve(import.meta.dirname, '../../../ahk-parallel.cjs');
	const run = (...args) => {
		try {
			execFileSync(process.execPath, args, { encoding: 'utf8', stdio: 'pipe' });
			return assert.fail('it ran');
		} catch (error) {
			return [error.status, error.stderr];
		}
	};
	assert.deepEqual(run(script, `--run-dir=${suite.folder}/x`), [
		2,
		'The AHK suite needs native Windows; macOS and Linux run their own Lua suites.\n'
	]);
	fs.rmSync(path.join(suite.folder, 'ahk'));
	const absent = suite.run();
	assert.deepEqual(
		[absent.status, absent.stderr],
		[2, 'AutoHotkey v2 is missing; set ERGOPTI_AHK_EXE.\n']
	);
});
