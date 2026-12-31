// tools/test/mutation/tools/test_runners/ahk_parallel_parts.test.js

/**
 * ==============================================================================
 * MODULE: The Parallel Windows Runner, Its Parts
 * DESCRIPTION:
 * How results are read and folded, how work is cut and told, and how a process
 * of AutoHotkey is started, bounded and settled.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const require = createRequire(import.meta.url);
const parallel = require('../../../ahk-parallel.cjs');
const TESTS = repoPaths.abs('ergoptia.windows', 'tests');
const MIB = 1024 * 1024;

/** Loads the runner's inner functions with processes the test plays. */
function parts({
	spawnSync = () => ({ status: 0, stdout: 'commit\n' }),
	execFile,
	spawn,
	env = {},
	tmp,
	globals
} = {}) {
	const console_ = fakeConsole();
	const { exports } = load(tool('test', 'ahk-parallel.cjs'), {
		console: console_,
		process: fakeProcess({ env: { KEPT: '1', ...env } }),
		globals,
		extra:
			'\nmodule.exports = { ...module.exports, settleProcess, dumpPlan, runProcess, minutes, verdictOf, headCommit, ahkExecutable, workerTempDir };',
		fakes: {
			fs,
			child_process: { spawnSync, execFile, spawn },
			os: { ...os, tmpdir: () => tmp ?? os.tmpdir() },
			'./ahk-session-resources.cjs': {},
			'./ahk-machine-lock.cjs': {}
		}
	});
	return { ...exports, console: console_ };
}

test('the defaults of a run are those the documentation gives', () => {
	const { workers, ...rest } = parallel.parseArguments([]);
	assert.ok(workers >= 1);
	assert.deepEqual(rest, {
		...{
			runDir: path.join(REPO, '.ahk-parallel'),
			only: '',
			fresh: false,
			rerunFailures: false,
			report: 0,
			acceptStale: false,
			waitMinutes: 0
		},
		...{
			chunkSeconds: 300,
			minChunkSeconds: 60,
			workerMemoryMb: 500,
			reservedMemoryMb: 1024,
			chunkMaxTests: 1000,
			unknownTestMs: 1000
		},
		...{
			processCapMinutes: 30,
			maxEmptyProcesses: 8,
			reportRows: 30,
			lockWaitMinutes: 180,
			planTimeoutMs: 300000
		}
	});
	const given = parallel.parseArguments([
		'--workers=3',
		'--run-dir=x',
		'--chunk-seconds=5',
		'--fresh',
		'--accept-stale',
		'--wait=2.5'
	]);
	assert.deepEqual(
		[
			given.workers,
			given.runDir,
			given.chunkSeconds,
			given.fresh,
			given.acceptStale,
			given.waitMinutes
		],
		[3, path.resolve('x'), 5, true, true, 2.5]
	);
	for (const [args, said] of [
		[['--workers=1.5'], '--workers needs a positive integer.'],
		[['--chunk-seconds=0'], '--chunkSeconds needs a positive integer.'],
		[['--wait=-1'], '--wait needs a number of minutes.'],
		[['--wait=soon'], '--wait needs a number of minutes.'],
		[['--fresh', '--rerun-failures'], '--fresh forgets the failures --rerun-failures would rerun.'],
		[['--x=1'], 'Unknown option: --x=1']
	])
		assert.throws(() => parallel.parseArguments(args), { message: said });
	assert.equal(parallel.parseArguments(['--wait=0']).waitMinutes, 0);
	assert.equal(parallel.parseArguments(['--rerun-failures']).rerunFailures, true);
});

test('half the processors work, as many as the memory left holds', () => {
	const workers = (cpus, mib) => parallel.defaultWorkers(cpus, mib * MIB);
	assert.deepEqual(
		[workers(8, 1e6), workers(7, 1e6), workers(1, 1e6), workers(8, 0)],
		[4, 3, 1, 1]
	);
	assert.deepEqual([workers(8, 1024 + 1500), workers(8, 1024 + 1499)], [3, 2]);
});

const lines = (...rows) => rows.join('\n');

test('results are read by the name their test announced', () => {
	assert.equal(parallel.parseTap('\uFEFF1..4').plan, 4, 'a mark before the plan is no part of it');
	const tap = parallel.parseTap(
		lines(
			'RUNNING 1/3 - a',
			'ok 1 - a said more',
			'# duration_ms 1 2.5',
			'RUNNING 2/3 - b',
			`not ok 2 - b ${'x'.repeat(600)}`,
			'RUNNING 3/3 - c',
			'# duration_ms 9 1.0'
		)
	);
	assert.deepEqual(tap, {
		plan: null,
		results: [
			{ name: 'a', status: 'ok', detail: '', ms: 2.5 },
			{ name: 'b', status: 'not ok', detail: 'x'.repeat(500), ms: null }
		],
		unfinished: ['c']
	});
});

test('the tests of one name keep their worst result; another run of it starts again', () => {
	const entries = { a: { status: 'not ok', detail: 'before', ms: 9 } };
	const result = (status, detail, ms) => ({ name: 'a', status, detail, ms });
	parallel.foldResults(entries, [result('ok', '', 1)]);
	assert.deepEqual(entries.a, { status: 'ok', detail: '', ms: 1 });
	parallel.foldResults(entries, [
		result('ok', '', null),
		result('not ok', 'why', 2),
		result('skip', 'x', 3)
	]);
	assert.deepEqual(entries.a, { status: 'not ok', detail: 'why', ms: 5 });
});

test('a process is settled by what it answered', () => {
	const { settleProcess } = parts();
	const settle = (list, tap, status, names = list) => {
		const entries = {};
		const counts = new Map();
		for (const name of names) counts.set(name, (counts.get(name) || 0) + 1);
		return { entries, ...settleProcess(entries, list, parallel.parseTap(tap), status, counts) };
	};
	const ran = (index, name, word = 'ok') =>
		lines(`RUNNING ${index}/9 - ${name}`, `${word} ${index} - ${name}`);
	// The second « twin » comes after « b », which the process died in.
	const died = settle(['twin', 'b', 'c'], lines(ran(1, 'twin'), 'RUNNING 2/9 - b'), 7, [
		'twin',
		'b',
		'twin',
		'c'
	]);
	assert.deepEqual(died, {
		entries: {
			b: { status: 'not ok', detail: 'no result: the process ended with status 7', ms: 0 }
		},
		seen: 0,
		requeue: ['twin', 'c']
	});
	const silent = settle(['a', 'b'], '', 3);
	assert.deepEqual([Object.keys(silent.entries), silent.requeue, silent.seen], [['a'], ['b'], 0]);
	const late = settle(['a', 'b', 'c'], lines(ran(1, 'a'), ran(2, 'b'), ran(3, 'c')), 5);
	assert.deepEqual(
		Object.values(late.entries).map(({ status, detail }) => [status, detail]),
		[
			['ok', ''],
			['ok', ''],
			['not ok', 'the process ended with status 5 after its last test']
		]
	);
	assert.deepEqual([late.seen, late.requeue], [3, []]);
	const failed = settle(['a', 'b'], lines(ran(1, 'a', 'not ok'), ran(2, 'b')), 1);
	assert.equal(failed.entries.b.status, 'ok', 'a failed test explains the status');
	assert.equal(settle(['a'], ran(1, 'a'), 0).entries.a.status, 'ok');
});

test('a chunk holds its seconds of tests, to the last millisecond', () => {
	const limits = { chunkSeconds: 1, chunkMaxTests: 9, unknownTestMs: 400 };
	const take = (names, durations, more) =>
		parallel.takeChunk(names, durations, { ...limits, ...more });
	assert.deepEqual(take(['a', 'b'], { a: 500, b: 500 }), ['a', 'b']);
	assert.deepEqual(take(['a', 'b'], { a: 500, b: 501 }), ['a']);
	assert.deepEqual(take(['a', 'b'], { a: 0, b: 0 }), ['a', 'b']);
	assert.deepEqual(take([], {}), []);
	assert.deepEqual(take(['a', 'b', 'c'], { a: 0, b: 0, c: 0 }, { chunkMaxTests: 2 }), ['a', 'b']);
});

test('a ledger is told slowest first, by test then by file', () => {
	const entries = {
		a: { ms: 1000 },
		b: { ms: 60999 },
		c: { ms: 2000 },
		d: { ms: 3 },
		e: { ms: 1450 },
		never: { ms: 0 }
	};
	const plan = { a: 'x.ahk', b: 'y.ahk', c: 'x.ahk', d: 'z.ahk' };
	assert.equal(
		parallel.formatReport({ entries, plan }, 3),
		lines(
			'5 timed tests, 1.1 CPU-minutes of test time, median 1450.0 ms.',
			'',
			'Slowest tests (s):',
			'    61.0  b',
			'     2.0  c',
			'     1.4  e',
			'',
			'Slowest files (s):',
			'    61.0  y.ahk',
			'     3.0  x.ahk',
			'     1.4  (not in plan)'
		)
	);
	assert.match(
		parallel.formatReport({ entries: {} }, 3),
		/^0 timed tests, 0\.0 CPU-minutes of test time, median 0\.0 ms\./
	);
	const even = { a: { ms: 1 }, b: { ms: 2 }, c: { ms: 3 }, d: { ms: 4 } };
	assert.match(parallel.formatReport({ entries: even }, 1), /median 3\.0 ms/);
	const minutes = { a: { ms: 180001 } };
	assert.match(
		parallel.formatReport({ entries: { ...minutes, b: { ms: 26999 } } }, 1),
		/, 3\.5 CPU-minutes/,
		'a minute is sixty seconds'
	);
});

test('a file is as slow as all its tests, and a minute is rounded once', () => {
	const entries = { p: { ms: 4000 }, q: { ms: 3000 }, r: { ms: 3000 } };
	const plan = { p: 'one.ahk', q: 'many.ahk', r: 'many.ahk' };
	assert.deepEqual(parallel.formatReport({ entries, plan }, 3).split('\n').slice(-2), [
		'     6.0  many.ahk',
		'     4.0  one.ahk'
	]);
	assert.match(parallel.formatReport({ entries: { a: { ms: 134999 } } }, 1), /, 2\.2 CPU/);
});

test('a planned test without a result is red, and is counted apart', () => {
	const { verdictOf } = parts();
	const ok = { status: 'ok', detail: '' };
	const red = { status: 'not ok', detail: '— why' };
	const missing = (count) => `${count} planned test(s) have no result.`;
	assert.deepEqual(
		verdictOf(['a', 'b', 'c'], { a: ok, b: { ...ok, status: 'skip' }, c: ok, z: red }),
		{
			reds: [],
			green: '3/3 green.',
			code: 0
		}
	);
	assert.deepEqual(verdictOf(['a', 'b', 'c', 'd'], { a: ok, b: red }), {
		reds: ['not ok - b — why', missing(2)],
		green: '1/4 green.',
		code: 1
	});
	assert.deepEqual(verdictOf(['a', 'b'], { a: ok }), {
		reds: [missing(1)],
		green: '1/2 green.',
		code: 1
	});
	assert.deepEqual(verdictOf(['a'], { a: red }), {
		reds: ['not ok - a — why'],
		green: '0/1 green.',
		code: 1
	});
});

test('a phase is told in minutes', () => {
	assert.deepEqual([90000, 3e9].map(parts().minutes), ['1.5', '50000.0']);
});

test('the commit is the one Git says, or an error', () => {
	const asked = [];
	const { headCommit } = parts({
		spawnSync: (...given) => (asked.push(given), { status: 0, stdout: 'abc\n' })
	});
	assert.equal(headCommit(), 'abc');
	assert.deepEqual(asked, [['git', ['rev-parse', 'HEAD'], { cwd: REPO, encoding: 'utf8' }]]);
	assert.throws(
		() =>
			parts({
				spawnSync: () => ({ status: 128, stdout: '', stderr: 'no repository' })
			}).headCommit(),
		{ message: 'git rev-parse failed: no repository' }
	);
});

test('the interpreter is the one named, or the one Windows installs', (t) => {
	const looked = [];
	t.mock.method(fs, 'existsSync', (file) => (looked.push(file), true));
	assert.equal(parts().ahkExecutable(), 'C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe');
	assert.equal(parts({ env: { ERGOPTI_AHK_EXE: 'mine' } }).ahkExecutable(), 'mine');
	assert.deepEqual(looked, ['C:/Program Files/AutoHotkey/v2/AutoHotkey64.exe', 'mine']);
});

/** Asks for a plan whose process does this. */
function plan(t, writes, error = null, stderr = '') {
	const runDir = temporary(t);
	const file = path.join(runDir, 'plan.tsv');
	fs.writeFileSync(file, 'm\told\told');
	const asked = [];
	const { dumpPlan } = parts({
		execFile(...given) {
			asked.push(given.slice(0, 3));
			assert.ok(!fs.existsSync(file), 'the plan of an earlier run is gone first');
			if (writes !== undefined) fs.writeFileSync(file, writes);
			given[3](error, '', stderr);
		}
	});
	return { runDir, asked, answer: dumpPlan('ahk', runDir) };
}

test('the plan is asked of a dry run, and read by test and file', async (t) => {
	const { runDir, asked, answer } = plan(
		t,
		`\uFEFFm\t${TESTS}/unit\\deep\\a.ahk\tname\twith a tab\r\n\r\nm\t${TESTS}/b.ahk\tb\r\n`
	);
	assert.deepEqual(await answer, [
		{ name: 'name\twith a tab', file: 'unit/deep/a.ahk' },
		{ name: 'b', file: 'b.ahk' }
	]);
	assert.deepEqual(asked, [
		[
			'ahk',
			[
				'/force',
				'/ErrorStdOut',
				'run_all.ahk',
				'--dry-run',
				`--dump-plan=${path.join(runDir, 'plan.tsv')}`
			],
			{
				cwd: TESTS,
				env: { KEPT: '1', ERGOPTI_AHK_RESULTS_FILE: path.join(runDir, 'plan.tap') },
				encoding: 'utf8',
				maxBuffer: 256 * MIB,
				timeout: 300000
			}
		]
	]);
	assert.deepEqual(await plan(t, '\uFEFF').answer, [], 'a mark alone is no row');
});

test('no plan, or the plan of a run that failed, is an error with its words', async (t) => {
	await assert.rejects(plan(t, undefined).answer, {
		message: 'The suite produced no plan (exit 0): '
	});
	const said = `ab${'x'.repeat(2500)}`;
	await assert.rejects(plan(t, 'm\ta\tb', { code: 2 }, said).answer, {
		message: `The suite produced no plan (exit 2): ${said.slice(0, 2000)}`
	});
});

test('a worker has a temporary folder of its own, never in the checkout', (t) => {
	const tmp = temporary(t);
	const made = parts({ tmp }).workerTempDir(4);
	assert.deepEqual(
		[path.dirname(made), path.basename(made).startsWith('ergopti-ahk-w4-')],
		[tmp, true]
	);
	const inside = fs.mkdtempSync(path.join(REPO, tool('test', '.parallel-')));
	t.after(() => fs.rmSync(inside, { recursive: true, force: true }));
	assert.throws(
		() => parts({ tmp: inside }).workerTempDir(1),
		/^Error: The system temporary directory .* is inside the checkout\.$/
	);
});

/** Runs one process of the suite, played by the test. */
function process_(t, plays, list = ['a', 'b']) {
	const runDir = temporary(t);
	const child = Object.assign(new EventEmitter(), { pid: 99 });
	const asked = [];
	const killed = [];
	const world = parts({
		spawnSync: (...given) => (killed.push(given), { status: 0 }),
		spawn(...given) {
			asked.push(given);
			const [, args, options] = given;
			const tap = options.env.ERGOPTI_AHK_RESULTS_FILE;
			const stale = fs.existsSync(tap);
			setImmediate(() =>
				plays({
					child,
					tap,
					stale,
					read: () => fs.readFileSync(args.at(-1).slice('--list='.length), 'utf8')
				})
			);
			return child;
		}
	});
	const ledger = { plan: { a: 'x', b: 'x' }, entries: {} };
	const context = {
		exe: 'ahk',
		options: { runDir, processCapMinutes: 30 },
		ledger,
		ledgerFile: path.join(runDir, 'ledger.json'),
		counts: new Map(list.map((name) => [name, 1]))
	};
	return {
		runDir,
		child,
		asked,
		killed,
		ledger,
		console: world.console,
		run: () => world.runProcess(context, 2, list)
	};
}

test('a process is given its list, its results and its own temporary folder', async (t) => {
	let seen;
	const world = process_(t, ({ child, tap, stale, read }) => {
		seen = { stale, list: read() };
		fs.writeFileSync(tap, lines('RUNNING 1/2 - a', 'ok 1 - a', 'RUNNING 2/2 - b', 'ok 2 - b'));
		child.emit('close', 0);
	});
	const folder = path.join(world.runDir, 'w2');
	fs.mkdirSync(folder);
	fs.writeFileSync(path.join(folder, 'results.tap'), 'of an earlier process');
	assert.deepEqual(await world.run(), { requeue: [], empty: false });
	assert.deepEqual(seen, { stale: false, list: 'a\nb\n' });
	const [[exe, args, options]] = world.asked;
	assert.deepEqual(
		[exe, args],
		['ahk', ['/force', '/ErrorStdOut', 'run_all.ahk', `--list=${path.join(folder, 'list.txt')}`]]
	);
	const { TEMP, TMP, ...env } = options.env;
	assert.equal(TEMP, TMP);
	assert.ok(!fs.existsSync(TEMP));
	assert.deepEqual(env, { KEPT: '1', ERGOPTI_AHK_RESULTS_FILE: path.join(folder, 'results.tap') });
	assert.deepEqual([options.cwd, options.stdio], [TESTS, 'ignore']);
	assert.deepEqual(
		JSON.parse(fs.readFileSync(path.join(world.runDir, 'ledger.json'), 'utf8')),
		world.ledger
	);
	assert.deepEqual(world.console.out, ['w2: 2/2 in 0.0 min; ok 2, skip 0, not ok 0, of 2']);
	assert.deepEqual(
		fs.readdirSync(world.runDir).sort(),
		['ledger.json', 'w2'],
		'no half-written ledger'
	);
});

test('a process that wrote no result is told as it is', async (t) => {
	const world = process_(t, ({ child }) => child.emit('close', 4));
	assert.deepEqual(await world.run(), { requeue: ['b'], empty: true });
	assert.equal(world.ledger.entries.a.detail, 'no result: the process ended with status 4');
});

test('a process is ended with its children after half an hour, and not once it has ended', async (t) => {
	t.mock.timers.enable({ apis: ['setTimeout', 'Date'] });
	const world = process_(t, () => {});
	const running = world.run();
	t.mock.timers.tick(30 * 60000 - 1);
	assert.deepEqual(world.killed, []);
	t.mock.timers.tick(1);
	assert.deepEqual(world.killed, [['taskkill', ['/PID', '99', '/T', '/F'], { stdio: 'ignore' }]]);
	t.mock.timers.tick(3e9 - 30 * 60000);
	world.child.emit('close', null);
	await running;
	assert.match(world.console.out[0], / in 50000\.0 min; /);
	const quick = process_(t, () => {});
	const ended = quick.run();
	quick.child.emit('close', 0);
	await ended;
	t.mock.timers.tick(60 * 60000);
	assert.deepEqual(quick.killed, []);
});
