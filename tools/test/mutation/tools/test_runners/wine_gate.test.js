// tools/test/mutation/tools/test_runners/wine_gate.test.js

/**
 * ==============================================================================
 * MODULE: The Wine Gate And Its Ledger
 * DESCRIPTION:
 * What verify-change asks of the Wine suite on the change and on its base, what a
 * run without a report is, and what the ledger says and answers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const require = createRequire(import.meta.url);
const realLedger = require('../../../lib/ahk-wine-ledger.cjs');
const WINDOWS = repoPaths.rel('ergoptia.windows');
const EMPTY = { loadFailures: [], tests: [], notRun: [], unlisted: [], listed: [], stale: [] };

/** Loads the gate on a host, whose suite answers with these reports in turn. */
function gate({ unavailable = null, reports = [EMPTY], ended = { status: 0 } } = {}) {
	const calls = [];
	const console_ = fakeConsole();
	const { exports } = load(tool('test', 'lib', 'wine-gate.cjs'), {
		process: fakeProcess({ execPath: '/node' }),
		console: console_,
		fakes: {
			fs,
			child_process: {
				spawnSync(command, args, options) {
					const value = (name) => args.find((one) => one.startsWith(name))?.slice(name.length);
					const list = value('--files=');
					const report = value('--report=');
					calls.push({
						command,
						args,
						options,
						files: list && fs.readFileSync(list, 'utf8'),
						folder: path.dirname(report)
					});
					const answer = reports[Math.min(calls.length, reports.length) - 1];
					if (answer) fs.writeFileSync(report, JSON.stringify(answer));
					return ended;
				}
			},
			'./gate-interruption.cjs': { wasInterrupted: ({ signal }) => signal === 'SIGINT' },
			'./wine-host.cjs': { unavailable: () => unavailable },
			'./ahk-wine-ledger.cjs': realLedger
		}
	});
	const asked = () =>
		calls.map(({ args }) => args.slice(1).filter((one) => !/^--(?:report|files)=/.test(one)));
	return { ...exports, calls, asked, console: console_ };
}

test('each gate of the change asks for its own run', () => {
	const { run, calls, asked } = gate();
	const suite = path.join(REPO, tool('test', 'run-ahk-wine-suite.cjs'));
	const driver = `--driver=${path.join('/root', WINDOWS)}`;
	assert.deepEqual(run('g', 'load-check', ['ignored'], '/root'), { status: 0, wine: EMPTY });
	run('g', 'e2e', undefined, '/root');
	run('g', 'suite', undefined, '/root');
	run('g', 'suite', [`${WINDOWS}/tests/unit/a.ahk`, `${WINDOWS}/tests/meta/b.ahk`], '/root');
	assert.deepEqual(asked(), [
		['--load-check', driver],
		['--e2e', driver],
		['--all', '--budget=3600', driver],
		['--with-meta', driver]
	]);
	assert.deepEqual(
		calls.map(({ files }) => files),
		[undefined, undefined, undefined, 'unit/a.ahk\nmeta/b.ahk\n']
	);
	for (const { command, args, options, folder } of calls) {
		assert.deepEqual(
			[command, args[0], options],
			['/node', suite, { cwd: '/root', stdio: 'inherit' }]
		);
		assert.ok(path.basename(folder).startsWith('verify-change-wine-') && !fs.existsSync(folder));
	}
});

test('a host without Wine defers the gate and says why', () => {
	const { run, calls } = gate({ unavailable: 'no Wine' });
	assert.deepEqual(run('ahk-suite', 'suite', [], '/r'), {
		skipped: 'the Windows CI alone runs ahk-suite: no Wine'
	});
	assert.deepEqual(calls, []);
});

test('a run without a report is an error, whatever its status', () => {
	const silent = gate({ reports: [null] }).run('g', 'e2e', null, '/r');
	assert.equal(silent.status, 0);
	assert.equal(silent.error.message, 'the Wine run ended without a report');
	const stopped = gate({ reports: [null], ended: { status: null, signal: 'SIGINT' } }).run(
		'g',
		'e2e',
		null,
		'/r'
	);
	assert.deepEqual(stopped, { status: null, signal: 'SIGINT' }, 'an interruption stays one');
});

test('the base runs the red files it has, with its own driver', (t) => {
	const root = temporary(t);
	const tests = path.join(root, 'old', 'windows', 'tests');
	fs.mkdirSync(path.join(tests, 'unit'), { recursive: true });
	fs.writeFileSync(path.join(tests, 'unit', 'a.ahk'), '');
	const world = gate();
	const driver = `--driver=${path.dirname(tests)}`;
	assert.deepEqual(
		world.baseReport('ahk-suite', 'suite', ['unit/a.ahk', 'unit/new.ahk'], root, tests),
		EMPTY
	);
	assert.deepEqual([world.calls[0].files, world.asked()[0]], ['unit/a.ahk\n', [driver]]);
	assert.deepEqual(world.console.out, [
		'verify-change: running ahk-suite reds on the base under Wine...'
	]);
	assert.equal(world.baseReport('ahk-suite', 'suite', ['unit/new.ahk'], root, tests), null);
	assert.equal(world.calls.length, 1, 'a base without the files runs nothing');
	world.baseReport('ahk-parse', 'load-check', [], root, tests);
	world.baseReport('ahk-e2e', 'e2e', [], root, tests);
	assert.deepEqual(world.asked().slice(1), [
		['--load-check', driver],
		['--e2e', driver]
	]);
	for (const [mode, files] of [
		['suite', ['unit/a.ahk']],
		['suite', []],
		['e2e', []]
	])
		assert.equal(
			gate({ reports: [null] }).baseReport('g', mode, files, root, tests),
			null,
			'no report, no answer'
		);
});

test('a red is run again alone on the change, then asked of the base', () => {
	const red = { file: 'unit/a.ahk', test: 'types', status: 'fail', detail: '' };
	const report = { ...EMPTY, tests: [red], unlisted: [red] };
	const world = gate({ reports: [report] });
	const base = [];
	const verdict = world.judge('ahk-suite', 'suite', report, '/root', (...given) => {
		base.push(given);
		return report;
	});
	assert.deepEqual([verdict.blocking, verdict.preExisting], [[], ['unit/a.ahk - types']]);
	assert.deepEqual(base, [['ahk-suite', 'suite', ['unit/a.ahk']]]);
	assert.deepEqual(world.asked(), [[`--driver=${path.join('/root', WINDOWS)}`]]);
	assert.equal(world.calls[0].files, 'unit/a.ahk\n');
	assert.deepEqual(world.console.out, [
		'verify-change: re-running 1 red test file(s) under Wine...'
	]);
});

/** Loads the ledger's module with a file and a console of the test. */
function ledger(content) {
	const console_ = fakeConsole();
	const { exports } = load(tool('test', 'lib', 'ahk-wine-ledger.cjs'), {
		console: console_,
		fakes: { fs: content ? { readFileSync: () => JSON.stringify(content) } : fs }
	});
	return { ...exports, console: console_ };
}
const one = (name, status, detail = '') => ({ file: 'unit/a.ahk', test: name, status, detail });

test('the ledger is read by file, from its folders', () => {
	const { read } = ledger({
		wine: 'w',
		causes: {},
		tests: { unit: { 'a.ahk': { x: 'c' } }, 'meta/deep': { 'b.ahk': {} } }
	});
	assert.deepEqual(read(), {
		wine: 'w',
		causes: {},
		tests: { 'unit/a.ahk': { x: 'c' }, 'meta/deep/b.ahk': {} }
	});
	assert.equal(ledger().read().wine.startsWith('wine-'), true);
});

test('each result has one place in the verdict', () => {
	const { judge, WHOLE_FILE } = ledger();
	const book = {
		wine: 'wine-9.0',
		causes: { hard: {}, timing: { unstable: true } },
		tests: {
			'unit/a.ahk': { hard: 'hard', skipped: 'hard', shaky: 'timing', gone: 'hard' },
			'unit/b.ahk': { x: 'hard' }
		}
	};
	const results = [
		one('hard', 'fail'),
		one('shaky', 'pass'),
		one('skipped', 'skip'),
		one('new', 'abort'),
		one('fine', 'pass')
	];
	assert.deepEqual(judge(results, book, 'wine-9.0 x'), {
		unlisted: [one('new', 'abort')],
		listed: [{ ...one('hard', 'fail'), cause: 'hard' }],
		stale: [{ file: 'unit/a.ahk', test: 'gone', status: 'missing', detail: '', cause: 'hard' }]
	});
	const crashed = judge([one(WHOLE_FILE, 'abort')], book, 'wine-9.0');
	assert.deepEqual(
		[crashed.unlisted.length, crashed.stale],
		[1, []],
		'a crashed file says nothing of its tests'
	);
	const { detail, ...bare } = one('hard', 'fail');
	assert.equal(judge([bare], book, 'wine-9.0').listed.length, 1, 'a red may come without words');
});

test('what does not load is judged alone', () => {
	const { classifyRed } = ledger();
	const failure = (file) => ({ file, output: '' });
	const report = { ...EMPTY, loadFailures: [failure('a.ahk'), failure('b.ahk')] };
	const asked = [];
	const baseline = (files) => {
		asked.push(files);
		return { ...EMPTY, loadFailures: [failure('b.ahk')] };
	};
	const verdict = classifyRed(report, { retry: () => assert.fail('nothing to run'), baseline });
	assert.deepEqual(verdict, {
		...{ environment: [], passedAlone: [] },
		...{ blocking: ['a.ahk does not load or start'], preExisting: ['b.ahk does not load or start'] }
	});
	assert.deepEqual(asked, [[]]);
	const alone = classifyRed(report, { retry: () => {}, baseline: () => null });
	assert.equal(alone.blocking.length, 2, 'a base that cannot answer excuses nothing');
});

test('each file is run again once, whatever its reds', () => {
	const { classifyRed } = ledger();
	const asked = [];
	const reds = [one('x', 'fail'), one('y', 'fail')];
	const report = {
		...EMPTY,
		tests: reds,
		unlisted: reds,
		stale: [{ ...one('z', 'pass'), file: 'unit/b.ahk' }]
	};
	const retry = (files) => {
		asked.push(files);
		return report;
	};
	const { blocking } = classifyRed(
		{ ...report, tests: reds },
		{ retry, baseline: () => ({ ...EMPTY }) }
	);
	assert.deepEqual(asked, [['unit/a.ahk', 'unit/b.ahk']]);
	assert.deepEqual(blocking.sort(), [
		'unit/a.ahk - x',
		'unit/a.ahk - y',
		'unit/b.ahk - z (passes, remove it from the ledger)'
	]);
});

test('a process red at its end is cleared by a run of its file that ends well', () => {
	const { classifyRed, END_OF_PROCESS, WHOLE_FILE } = ledger();
	for (const name of [END_OF_PROCESS, WHOLE_FILE]) {
		const red = one(name, 'abort');
		const verdict = (again) =>
			classifyRed(
				{ ...EMPTY, tests: [red], unlisted: [red] },
				{ retry: () => again, baseline: () => null }
			);
		assert.equal(verdict({ ...EMPTY, tests: [one('x', 'pass')] }).blocking.length, 0);
		assert.equal(
			verdict({ ...EMPTY, tests: [{ ...one('x', 'pass'), file: 'unit/b.ahk' }] }).blocking.length,
			1
		);
		assert.equal(verdict({ ...EMPTY, tests: [red], unlisted: [red] }).blocking.length, 1);
	}
});

test('a run is told, and only a red or a stale entry fails it', () => {
	const { print, console: said } = ledger();
	const verdict = (more) => ({ unlisted: [], listed: [], stale: [], ...more });
	const tests = [
		...['a', 'b', 'e'].map((name) => one(name, 'pass')),
		one('c', 'skip'),
		one('d', 'fail')
	];
	assert.equal(print(tests, [], verdict({ listed: [one('d', 'fail')] }), 61.6), 0);
	assert.deepEqual(said.lines, [
		[
			'log',
			'  Under Wine: 3 passed, 0 failed, 1 listed as impossible under Wine, 0 stale entries, 1 not executed, in 62 s.'
		]
	]);
	said.lines.length = 0;
	assert.equal(print([], ['x.ahk', 'y.ahk'], verdict(), 0), 0);
	assert.deepEqual(said.out[0], '  The time budget left 2 file(s) to the Windows CI: x.ahk, y.ahk');
	said.lines.length = 0;
	assert.equal(print([], [], verdict({ unlisted: [one('n', 'fail', 'why')] }), 0), 1);
	assert.deepEqual(said.err, ['  not ok unit/a.ahk - n\n      why']);
	said.lines.length = 0;
	const stale = [
		{ ...one('p', 'pass'), cause: 'c' },
		{ ...one('q', 'missing'), cause: 'c' }
	];
	assert.equal(print([], [], verdict({ stale }), 0), 1);
	assert.deepEqual(said.err, [
		'  passes but is listed (c): unit/a.ahk - p',
		'  is gone but is listed (c): unit/a.ahk - q',
		'  Remove these entries from ahk-wine-ledger.json: it only shrinks.'
	]);
});

test('one stale entry, or one file left out, is told too', () => {
	const { print, console: said } = ledger();
	print(
		[],
		['x.ahk'],
		{ unlisted: [], listed: [], stale: [{ ...one('p', 'pass'), cause: 'c' }] },
		0
	);
	assert.equal(said.err.length, 2);
	assert.equal(said.out[0], '  The time budget left 1 file(s) to the Windows CI: x.ahk');
});

test('the end and the whole of a process have a name in the report', () => {
	const { WHOLE_FILE, END_OF_PROCESS } = ledger();
	assert.deepEqual([WHOLE_FILE, END_OF_PROCESS], ['(whole file)', '(end of the process)']);
});
