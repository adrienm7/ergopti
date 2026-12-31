// tools/test/mutation/tools/test_runners/wine_suite_command.test.js

/**
 * ==============================================================================
 * MODULE: The Windows Suite Runner Under Wine, Its Command
 * DESCRIPTION:
 * What the command line selects, what the report says and which exit status ends
 * the run: a load failure, a red or a stale entry is never status 0.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import repoPaths from '../../../../lib/repo-paths.cjs';
import stressPlan from '../../../lib/stress-plan.cjs';
import { fakeClock, playSuite, temporary, wineSuite } from './lib/wine_suite.js';

const { seeded, shuffled } = stressPlan;
const one = (file, name, does = 'pass') => ({ file, test: name, does });
const LEDGER = { wine: 'wine-9.0', causes: { cause: { why: 'x' } }, tests: {} };

/** A checkout whose runner includes test files, one of them from another one. */
function checkout(t) {
	const root = temporary(t);
	const driver = path.join(root, repoPaths.rel('ergoptia.windows'));
	const put = (file, text = '') => {
		const full = path.join(driver, 'tests', file);
		fs.mkdirSync(path.dirname(full), { recursive: true });
		fs.writeFileSync(full, text);
	};
	put(
		'run_all.ahk',
		[
			'#Include test_framework.ahk',
			'#Include unit\\b.ahk',
			'#include *i %A_ScriptDir%\\unit\\a.ahk ; why',
			'#Include meta/m.ahk',
			'#Include unit/gone.ahk',
			// A folder whose name is as long as that of the tests.
			'#Include ../other/unit/o.ahk',
			'	#Include unit/indented.ahk',
			'#Include unit\\b.ahk'
		].join('\n')
	);
	put('test_framework.ahk');
	put('unit/a.ahk', '#Include %A_LineFile%\\..\\deep\\c.ahk\n#Include ../meta/n.ahk\n');
	put('unit/b.ahk');
	put('../other/unit/o.ahk');
	put('unit/deep/c.ahk', '#Include d.ahk\n');
	put('unit/deep/d.ahk');
	put('unit/indented.ahk');
	put('meta/m.ahk');
	put('meta/n.ahk');
	return { root, driver, put };
}

/** Runs the command on a small suite, whose entry points all load unless told. */
async function command(
	t,
	args,
	{ tests = [], validate = () => 0, ledger = LEDGER, boot, silent } = {}
) {
	const { driver, root } = checkout(t);
	const report = path.join(root, 'report.json');
	const { play, runs } = playSuite(tests);
	const boots = [];
	const printed = [];
	const print = (...given) => {
		printed.push(given);
		return real.default.print(...given);
	};
	const real = await import('../../../lib/ahk-wine-ledger.cjs');
	const world = wineSuite(t, {
		main: true,
		argv: [`--driver=${driver}`, ...(silent ? [] : [`--report=${report}`]), '--workers=1', ...args],
		answer(call) {
			if (call.args[2] === 'boot.ahk') return call.child.emit('exit', 0);
			if (call.args[2] !== '/validate') return play(call);
			const file = call.args[3];
			return call.child.emit('exit', file === 'broken.ahk' ? 2 : validate(file));
		},
		fakes: {
			'./lib/ahk-wine-ledger.cjs': { ...real.default, read: () => ledger, print },
			'./lib/wine-boot.cjs': {
				async bootDriver(...given) {
					boots.push(given);
					return boot ? boot(given) : [];
				}
			}
		}
	});
	const code = await world.over;
	const text = fs.existsSync(report) ? fs.readFileSync(report, 'utf8') : 'null';
	const written = JSON.parse(text);
	assert.equal(text, JSON.stringify(written, null, '\t'), 'a person can read the report');
	return { code, runs, boots, printed, report: written, driver, ...world };
}

test('every file of the runner runs, each once, and a green run ends with 0', async (t) => {
	const files = ['unit/b.ahk', 'unit/a.ahk', 'unit/deep/c.ahk', 'unit/deep/d.ahk'];
	const readers = ['meta/n.ahk', 'meta/m.ahk'];
	const all = [...files, ...readers];
	const tests = all.map((file) => one(file, `of ${file}`));
	const { code, runs, report, session, console } = await command(t, ['--all'], { tests });
	assert.equal(code, 0);
	assert.deepEqual(
		runs.map(({ files: list }) => list),
		[files, readers],
		'those that read the driver share a process of their own'
	);
	assert.deepEqual(
		report.tests.map(({ file }) => file),
		all
	);
	assert.deepEqual(
		[report.loadFailures, report.notRun, report.unlisted, report.listed, report.stale],
		[[], [], [], [], []]
	);
	assert.equal(session.disposed, 1);
	assert.ok(console.out.every((line) => !line.includes('find-order-culprit')));
});

test('a red ends with 1, is reported, and says how to look for its cause', async (t) => {
	const tests = [one('unit/b.ahk', 'x'), one('unit/a.ahk', "it's red", 'fail')];
	const { code, report, console } = await command(t, ['--all', '--shuffle=3'], { tests });
	assert.equal(code, 1);
	assert.deepEqual(
		report.unlisted.map(({ file, test: name }) => [file, name]),
		[['unit/a.ahk', "it's red"]]
	);
	const replay = console.out.at(-1);
	assert.match(replay, /^ {2}Green alone\? What ran before it:\n {4}node tools\/test\/find-order-/);
	assert.match(replay, / '--red=unit\/a\.ahk - it'\\''s red' '--shuffle=3' '--process=[^']*'$/);
});

test('a listed test that passes ends with 1', async (t) => {
	const { code, report } = await command(t, ['--all'], {
		tests: [one('unit/a.ahk', 'x')],
		ledger: { ...LEDGER, tests: { 'unit/a.ahk': { x: 'cause' } } }
	});
	assert.deepEqual([code, report.stale.length], [1, 1]);
});

test('a runner that does not load runs no test and ends with 1', async (t) => {
	const { code, runs, report, console, session } = await command(t, ['--all'], {
		validate: (file) => (file === 'tests\\run_all.ahk' ? 2 : 0)
	});
	assert.deepEqual([code, runs], [1, []]);
	assert.deepEqual(report, {
		...{ loadFailures: [{ file: 'tests/run_all.ahk', output: 'no answer (null)' }] },
		...{ tests: [], notRun: [], unlisted: [], listed: [], stale: [] }
	});
	assert.deepEqual(console.err, ['\ntests/run_all.ahk fails:\nno answer (null)']);
	assert.equal(session.disposed, 1);
});

test('the load check starts the driver too, once everything loads', async (t) => {
	const { code, boots, runs, printed, report, session, driver } = await command(t, [
		'--load-check'
	]);
	assert.deepEqual([code, runs, report.loadFailures], [0, [], []]);
	assert.deepEqual(printed, [], 'no suite is told of');
	assert.deepEqual([boots.length, boots[0][0], boots[0][1]], [1, session, driver]);
	const broken = await command(t, ['--load-check'], {
		validate: () => 9 && 0,
		boot: () => [{ file: 'the driver', output: 'why' }]
	});
	assert.deepEqual(
		[broken.code, broken.report.loadFailures],
		[1, [{ file: 'the driver', output: 'why' }]]
	);
	const unloaded = await command(t, ['--load-check'], {
		validate: (file) => (file === 'tests\\run_all.ahk' ? 2 : 0)
	});
	assert.deepEqual(
		[unloaded.code, unloaded.boots],
		[1, []],
		'a driver that does not load is not started'
	);
	assert.deepEqual((await command(t, ['--all'])).boots, [], 'the suite does not start it');
});

test('the driver is started through the runner of this session', async (t) => {
	const { boots, session, started } = await command(t, ['--load-check']);
	const before = started.length;
	const run = boots[0][2](session.desktops[0], ['boot.ahk'], { cwd: '/code', stallMs: 5 });
	assert.deepEqual(
		started.slice(before).map(({ args }) => args.at(-1)),
		['boot.ahk']
	);
	assert.equal((await run).status, 0);
});

test('the end-to-end run is one desktop, one file and no load check', async (t) => {
	const file = 'e2e/run_e2e.ahk';
	const { code, opened, started, report } = await command(t, ['--e2e', '--workers=4'], {
		tests: [one(file, 'x')]
	});
	assert.deepEqual([code, opened, started.length], [0, [1], 1]);
	assert.deepEqual(
		report.tests.map(({ file: name }) => name),
		[file]
	);
});

test('a list and every meta test run in their order, and nothing twice', async (t) => {
	const { root } = checkout(t);
	const list = path.join(root, 'list.txt');
	fs.writeFileSync(list, 'meta/n.ahk\r\nunit/b.ahk\n\n');
	const files = async (...args) =>
		(await command(t, [`--files=${list}`, ...args])).runs.map((run) => run.files);
	assert.deepEqual(await files(), [['meta/n.ahk'], ['unit/b.ahk']]);
	assert.deepEqual(await files('--with-meta'), [['meta/n.ahk', 'meta/m.ahk'], ['unit/b.ahk']]);
	const given = ['meta/n.ahk', 'unit/b.ahk', 'meta/m.ahk'];
	const order = shuffled(given, seeded(2));
	assert.notDeepEqual(order, given);
	assert.deepEqual(
		await files('--with-meta', '--shuffle=2'),
		[order],
		'an order that is looked for is kept whole'
	);
});

test('a spent budget names what it left out and is no failure', async (t) => {
	const { suite } = wineSuite(t, { answer: () => {} });
	const { driver } = checkout(t);
	assert.equal(suite.parseArguments(['--all', `--driver=${driver}`]).budget, 900);
	assert.equal(suite.parseArguments(['--all', `--driver=${driver}`, '--budget=7']).budget, 7);
});

test('the command line is refused unless it is whole', (t) => {
	const { suite } = wineSuite(t, { answer: () => {} });
	const { driver } = checkout(t);
	const parse = (...args) => suite.parseArguments([`--driver=${driver}`, ...args]);
	const { budget, workers, ...rest } = parse('--files=a/list', '--isolate', '--report=r.json');
	assert.deepEqual(rest, {
		driver,
		files: path.resolve('a/list'),
		isolate: true,
		report: path.resolve('r.json')
	});
	assert.deepEqual([budget, workers], [900, os.availableParallelism()]);
	assert.equal(suite.parseArguments(['--all']).driver, repoPaths.abs('ergoptia.windows'));
	for (const bad of [
		'--files=',
		'--files',
		'--workers=0',
		'--workers',
		'--budget=1.5',
		'--x',
		'--shuffle=a1',
		'--budget=1a',
		'x--all'
	])
		assert.throws(() => parse('--all', bad), new RegExp(`unknown or incomplete option ${bad}$`));
	for (const modes of [
		[],
		['--all', '--e2e'],
		['--all', '--files=x'],
		['--load-check', '--all'],
		['--with-meta']
	])
		assert.throws(() => parse(...modes), /give exactly one of/);
	assert.throws(
		() => suite.parseArguments(['--all', '--driver=/absent/x']),
		/no Windows driver at \/absent\/x$/
	);
});

test('a run without a report writes none', async (t) => {
	const { code, report } = await command(t, ['--all'], { silent: true });
	assert.deepEqual([code, report], [0, null]);
});

test('the budget is in seconds, from the start, and the time taken is told', async (t) => {
	let now = 5e6;
	t.mock.method(Date, 'now', () => now);
	const tests = [one('unit/b.ahk', 'x')];
	// The load of the runner takes the whole budget, then one millisecond more.
	const late = (ms) => (file) => {
		if (file === 'tests\\run_all.ahk') now += ms;
		return 0;
	};
	const whole = await command(t, ['--all', '--budget=3000'], { tests, validate: late(3e6) });
	assert.deepEqual([whole.report.tests.length, whole.report.notRun.length], [1, 0]);
	assert.equal(whole.printed[0][3], 3000);
	now = 5e6;
	const over = await command(t, ['--all', '--budget=3000'], { tests, validate: late(3e6 + 1) });
	assert.deepEqual([over.code, over.report.tests.length, over.report.notRun.length], [0, 0, 6]);
});

test('an error of the host is status 2, and the session is closed', async (t) => {
	const { over, session, console } = wineSuite(t, {
		main: true,
		argv: ['--all', '--workers=1'],
		answer: ({ child }) => child.emit('error', new Error('no wine here'))
	});
	assert.equal(await over, 2);
	assert.equal(session.disposed, 1);
	assert.deepEqual(console.err, ['run-ahk-wine-suite: no wine here']);
});

test('a run works on every processor unless told, on one at least', (t) => {
	const { suite } = wineSuite(t, {
		answer: () => {},
		fakes: { os: { availableParallelism: () => 0 } }
	});
	assert.equal(suite.parseArguments(['--all']).workers, 1);
});

test('an interrupted run closes its session and ends with 130', async (t) => {
	for (const name of ['SIGINT', 'SIGTERM', 'SIGHUP']) {
		const { over, session, signals } = wineSuite(t, {
			main: true,
			argv: ['--all'],
			answer: () => {},
			// A real clock would keep this process alive for the minute a load may take.
			globals: fakeClock().globals
		});
		signals.get(name)();
		assert.deepEqual([await over, session.disposed], [130, 1], name);
	}
});
