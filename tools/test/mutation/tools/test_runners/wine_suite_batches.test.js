// tools/test/mutation/tools/test_runners/wine_suite_batches.test.js

/**
 * ==============================================================================
 * MODULE: The Windows Suite Runner Under Wine, Its Processes
 * DESCRIPTION:
 * How one AutoHotkey process is watched and ended, what the load check believes,
 * and how files are cut, replayed and left out: every file is answered for.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';
import { fakeClock, hostPath, playSuite, wineSuite } from './lib/wine_suite.js';

const MINUTES = 60000;
const LATER = Date.now() + 60 * MINUTES;
const one = (file, name, does = 'pass') => ({ file, test: name, does });
const states = (tests) => tests.map(({ file, test: name, status }) => [file, name, status]);

test('a process is started on its desktop and its output kept', async (t) => {
	const { suite, session, started, stopped } = wineSuite(t, {
		answer({ child }) {
			child.stdout.emit('data', 'out ');
			child.stderr.emit('data', 'err');
			child.emit('exit', 3);
		}
	});
	const result = await suite.runAhk(session, session.desktops[0], ['a.ahk', '--x'], {
		cwd: '/there',
		env: { MORE: '1' },
		stallMs: 1000
	});
	assert.deepEqual(result, { status: 3, stopped: null, output: 'out err' });
	const [{ command, args, options, child }] = started;
	assert.deepEqual([command, args], ['wine', [session.ahk, '/ErrorStdOut', 'a.ahk', '--x']]);
	assert.deepEqual(options, {
		cwd: '/there',
		env: { DESKTOP: '0', MORE: '1' },
		stdio: ['ignore', 'pipe', 'pipe']
	});
	assert.deepEqual([child.stdout.encoding, child.stderr.encoding], ['utf8', 'utf8']);
	assert.deepEqual(stopped, [0], 'what the script left behind is stopped');
});

test('a process that cannot start is an error, not a red', async (t) => {
	const clock = fakeClock();
	const { suite, session } = wineSuite(t, {
		answer: ({ child }) => child.emit('error', new Error('no wine')),
		globals: clock.globals
	});
	await assert.rejects(suite.runAhk(session, session.desktops[0], [], { stallMs: 1 }), /no wine/);
	assert.equal(clock.active(), 0, 'its watch ends with it');
});

/** Watches a silent process while a clock runs; the desktop's stop ends it. */
async function watched(t, options, live) {
	const clock = fakeClock();
	let ready;
	const begun = new Promise((resolve) => (ready = resolve));
	const { suite, session, started, stopped } = wineSuite(t, {
		answer: () => ready(),
		globals: clock.globals
	});
	const file = path.join(session.root, 'results');
	const run = suite.runAhk(session, session.desktops[0], [], { cwd: '/', watch: file, ...options });
	await begun;
	live({ clock, file, stopped });
	started[0].child.emit('exit', null);
	assert.equal(clock.active(), 0);
	return { ...(await run), periods: clock.periods, stops: stopped.length };
}

test('a process silent for longer than the stall is stopped once', async (t) => {
	const result = await watched(t, { stallMs: 1000 }, ({ clock, stopped }) => {
		clock.advance(1000);
		assert.deepEqual(stopped, [], 'the limit itself is not past');
		clock.advance(250);
		assert.deepEqual(stopped, [0]);
		clock.advance(5000);
		assert.deepEqual(stopped, [0], 'the watch is over');
	});
	assert.equal(result.stopped, 'stall');
	assert.deepEqual([result.periods, result.stops], [[250], 2]);
});

test('each growth of the results is a sign of life', async (t) => {
	const result = await watched(t, { stallMs: 1000 }, ({ clock, file, stopped }) => {
		for (let line = 0; line < 5; line++) {
			clock.advance(1000);
			fs.appendFileSync(file, 'ok\n');
			clock.advance(250);
		}
		assert.deepEqual(stopped, []);
		clock.advance(1250);
		assert.deepEqual(stopped, [0], 'a file that no longer grows is not one');
	});
	assert.equal(result.stopped, 'stall');
});

test('results of one byte are a sign of life too', async (t) => {
	await watched(t, { stallMs: 1000 }, ({ clock, file, stopped }) => {
		fs.writeFileSync(file, '1');
		clock.advance(1250);
		assert.deepEqual(stopped, [], 'the time counts from the first look');
		clock.advance(250);
		assert.deepEqual(stopped, [0]);
	});
});

test('an entry point that does not answer is given a minute', async (t) => {
	const clock = fakeClock();
	const { suite, session, started, stopped } = wineSuite(t, {
		answer({ args, child }) {
			const file = args.at(-1);
			if (file === 'valid.ahk') child.emit('exit', 0);
			else if (file === 'broken.ahk') child.emit('exit', 2);
		},
		globals: clock.globals
	});
	const turn = () => new Promise((resolve) => setImmediate(() => setImmediate(resolve)));
	const check = suite.loadCheck(session, '/driver');
	while (started.length < 3) await turn();
	const before = stopped.length;
	clock.advance(60000);
	assert.equal(stopped.length, before);
	clock.advance(1, 1);
	assert.equal(stopped.length, before + 1);
	for (let at = 2; at < 5; at++) {
		while (started.length <= at) await turn();
		started[at].child.emit('exit', at === 2 ? null : 0);
	}
	const [{ output }, ...others] = await check;
	assert.deepEqual([output, others], ['no answer (stall)', []]);
});

test('the deadline ends a process that still answers', async (t) => {
	const deadline = 1_000_000 + 2000;
	const result = await watched(t, { stallMs: 9000, deadline }, ({ clock, stopped }) => {
		clock.advance(2000);
		assert.deepEqual(stopped, []);
		clock.advance(250);
		assert.deepEqual(stopped, [0]);
	});
	assert.equal(result.stopped, 'budget');
});

test('a process without results to watch only has its stall', async (t) => {
	const result = await watched(t, { stallMs: 500, watch: undefined }, ({ clock }) =>
		clock.advance(750)
	);
	assert.equal(result.stopped, 'stall');
});

/** Answers /validate: what the interpreter says of each script. */
const validates =
	(answers = {}, seen = []) =>
	({ args, options, child }) => {
		const file = args.at(-1);
		seen.push({ file, args: args.slice(1), cwd: options.cwd });
		const {
			status,
			output = '',
			ran
		} = answers[file] ?? {
			status: file === 'broken.ahk' ? 2 : 0
		};
		if (ran) fs.writeFileSync(path.join(options.cwd, 'ran.txt'), '');
		if (output) child.stdout.emit('data', output);
		child.emit('exit', status);
	};

test('the load check proves /validate on a good and a broken script first', async (t) => {
	const seen = [];
	const { suite, session, console } = wineSuite(t, { answer: validates({}, seen), desktops: 2 });
	assert.deepEqual(await suite.loadCheck(session, '/driver'), []);
	assert.deepEqual(
		seen.slice(0, 2).map(({ file, args, cwd }) => [file, args, cwd]),
		[
			['valid.ahk', ['/ErrorStdOut', '/validate', 'valid.ahk'], session.root],
			['broken.ahk', ['/ErrorStdOut', '/validate', 'broken.ahk'], session.root]
		]
	);
	const text = (name) => fs.readFileSync(path.join(session.root, name), 'utf8');
	assert.equal(text('valid.ahk'), '\uFEFFFileAppend("ran", "ran.txt")\n');
	assert.equal(text('broken.ahk'), '\uFEFFValue := (1 +\n');
	const entries = seen.slice(2);
	assert.ok(entries.every(({ cwd }) => cwd === '/driver'));
	assert.deepEqual(entries.map(({ file }) => file).slice(1), [
		'tests\\run_all.ahk',
		'tests\\e2e\\run_e2e.ahk'
	]);
	assert.match(entries[0].file, /^\w+\.ahk$/);
	assert.equal(console.out.length, 3);
	assert.ok(console.out.every((line) => /^ {2}loads: \S+\.ahk \(0\.\d s\)$/.test(line)));
});

for (const [what, answers, message] of [
	['refuses a good script', { 'valid.ahk': { status: 1 } }, /valid script 1, broken script 2/],
	['accepts a broken one', { 'broken.ahk': { status: 0 } }, /broken script 0, executed false/],
	['runs the script', { 'valid.ahk': { status: 0, ran: true } }, /executed true/]
])
	test(`a /validate that ${what} is not believed`, async (t) => {
		const { suite, session } = wineSuite(t, { answer: validates(answers) });
		await assert.rejects(suite.loadCheck(session, '/driver'), message);
	});

test('the load of each entry point is told with its seconds', async (t) => {
	let now = 0;
	t.mock.method(Date, 'now', () => (now += 1e6));
	const { suite, session, console } = wineSuite(t, { answer: validates() });
	await suite.loadCheck(session, '/driver');
	const seconds = console.out.map((line) => Number(/ \(([\d.]+) s\)$/.exec(line)[1]));
	assert.ok(
		seconds.every((took) => took > 0 && took < 1e5 && took % 1000 === 0),
		seconds.join()
	);
});

test('an entry point that does not load is named with what it said', async (t) => {
	const { suite, session, console } = wineSuite(t, {
		answer: validates({
			'tests\\run_all.ahk': { status: 2, output: ' reserved word \n' },
			'tests\\e2e\\run_e2e.ahk': { status: 2 }
		})
	});
	assert.deepEqual(await suite.loadCheck(session, '/driver'), [
		{ file: 'tests/run_all.ahk', output: 'reserved word' },
		{ file: 'tests/e2e/run_e2e.ahk', output: 'no answer (null)' }
	]);
	assert.match(console.out[1], /^ {2}DOES NOT LOAD: tests\/run_all\.ahk \(\d+\.\d s\)$/);
});

/** Runs a small suite and says what its processes ran. */
async function ran(t, tests, files, { desktops = 1, deadline = LATER, order, ...more } = {}) {
	const { play, runs } = playSuite(tests);
	const world = wineSuite(t, { answer: play, desktops, ...more });
	const driver = path.join(world.root, 'windows');
	fs.mkdirSync(path.join(driver, 'tests'), { recursive: true });
	const result = await world.suite.runSuite(world.session, driver, files, deadline, order);
	return { ...result, runs, world, driver };
}

test('the files of a run share one process per desktop, each run once', async (t) => {
	const files = ['unit/a.ahk', 'unit/b.ahk', 'unit/c.ahk'];
	const tests = files.map((file) => one(file, `of ${file}`));
	const { runs, processes, world, ...result } = await ran(t, tests, files, { desktops: 2 });
	assert.deepEqual(
		runs.map(({ files: list }) => list),
		[files.slice(0, 2), files.slice(2)]
	);
	assert.deepEqual(processes, [files.slice(0, 2), files.slice(2)]);
	assert.deepEqual(
		states(result.tests).sort(),
		tests.map(({ file, test: name }) => [file, name, 'pass'])
	);
	assert.deepEqual(result.notRun, []);
	assert.deepEqual(
		runs.map(({ owner }) => owner),
		[`wine${process.pid}-0`, `wine${process.pid}-1`]
	);
	const [first] = world.started;
	assert.deepEqual(first.args.slice(1, 3), ['/ErrorStdOut', 'run_all.ahk']);
	assert.equal(first.args.length, 5, 'neither a list nor an order is asked for');
	assert.equal(first.options.cwd, path.join(world.root, 'windows', 'tests'));
	const folder = path.dirname(hostPath(first.options.env.ERGOPTI_AHK_RESULTS_FILE));
	assert.ok(path.basename(folder).startsWith('batch-'));
	assert.deepEqual(fs.readdirSync(world.root), ['windows'], 'the folder of a batch goes with it');
});

test('a process runs sixty files at most, and one alone when isolated', async (t) => {
	const files = Array.from({ length: 61 }, (_, at) => `unit/${at}.ahk`);
	const tests = files.map((file) => one(file, 'x'));
	const { runs } = await ran(t, tests, files);
	assert.deepEqual(
		runs.map(({ files: list }) => list.length),
		[60, 1]
	);
	const alone = await ran(t, tests, files.slice(0, 2), { order: { isolate: true } });
	assert.deepEqual(
		alone.runs.map(({ files: list }) => list),
		[['unit/0.ahk'], ['unit/1.ahk']]
	);
});

test('two desktops share two files', async (t) => {
	const files = ['unit/a.ahk', 'unit/b.ahk'];
	const tests = files.map((file) => one(file, 'x'));
	const { runs } = await ran(t, tests, files, { desktops: 2 });
	assert.deepEqual(
		runs.map(({ files: list }) => list),
		[['unit/a.ahk'], ['unit/b.ahk']]
	);
});

test('a batch still starts at the deadline itself', async (t) => {
	const { globals } = fakeClock();
	const { notRun, runs } = await ran(t, [one('unit/a.ahk', 'x')], ['unit/a.ahk'], {
		globals,
		deadline: 1_000_000
	});
	assert.deepEqual([notRun, runs.length], [[], 1]);
});

test('no file at all runs nothing', async (t) => {
	const { tests, notRun, processes, runs } = await ran(t, [], []);
	assert.deepEqual([tests, notRun, processes, runs], [[], [], [], []]);
});

test('files that register no test end their batch', async (t) => {
	const { tests, notRun, processes, runs } = await ran(t, [], ['unit/a.ahk']);
	assert.deepEqual([tests, notRun, processes, runs.length], [[], [], [], 1]);
});

test('a crash is replayed alone, its neighbors without it, its later tests after it', async (t) => {
	const tests = [
		one('unit/a.ahk', 'before'),
		one('unit/b.ahk', 'first'),
		one('unit/b.ahk', 'dies', 'crash'),
		one('unit/b.ahk', 'later'),
		one('unit/c.ahk', 'after')
	];
	const files = ['unit/a.ahk', 'unit/b.ahk', 'unit/c.ahk'];
	const { runs, processes, world, ...result } = await ran(t, tests, files);
	assert.deepEqual(
		runs.map(({ files: list, only }) => [list, only]),
		[
			[files, undefined],
			[['unit/c.ahk'], undefined],
			[['unit/b.ahk'], undefined],
			[['unit/b.ahk'], ['later']]
		]
	);
	assert.deepEqual(states(result.tests), [
		['unit/a.ahk', 'before', 'pass'],
		['unit/c.ahk', 'after', 'pass'],
		['unit/b.ahk', 'first', 'pass'],
		['unit/b.ahk', 'dies', 'abort'],
		['unit/b.ahk', 'later', 'pass']
	]);
	assert.deepEqual(processes, [files, ['unit/c.ahk'], ['unit/b.ahk']]);
	assert.match(
		world.console.out[0],
		/^ {2}replaying unit\/b\.ahk alone: AutoHotkey exited 5 .*boom$/
	);
});

test('a crash with no neighbor left waiting is only replayed alone', async (t) => {
	const tests = [one('unit/a.ahk', 'x'), one('unit/b.ahk', 'dies', 'crash')];
	const { runs } = await ran(t, tests, ['unit/a.ahk', 'unit/b.ahk']);
	assert.deepEqual(
		runs.map(({ files: list }) => list),
		[['unit/a.ahk', 'unit/b.ahk'], ['unit/b.ahk']]
	);
});

test('what the deadline leaves out is named, never passed', async (t) => {
	const files = ['unit/a.ahk', 'unit/b.ahk'];
	const { tests, notRun, runs } = await ran(t, [one('unit/a.ahk', 'x')], files, {
		deadline: Date.now() - 1
	});
	assert.deepEqual([tests, notRun, runs], [[], files, []]);
});

test('a process the deadline ends leaves its unfinished files not run', async (t) => {
	const tests = [one('unit/a.ahk', 'x'), one('unit/b.ahk', 'y', 'hang')];
	/** Runs files whose process is still silent once the deadline is past. */
	const cut = (files) => {
		const clock = fakeClock();
		const { play } = playSuite(tests);
		const answer = (call) => {
			play(call);
			clock.advance(3000);
			call.child.emit('exit', null);
		};
		return ran(t, [], files, { answer, globals: clock.globals, deadline: 1_000_000 + 1000 });
	};
	const both = await cut(['unit/a.ahk', 'unit/b.ahk']);
	assert.deepEqual(states(both.tests), [['unit/a.ahk', 'x', 'pass']]);
	assert.deepEqual([both.notRun, both.world.console.out], [['unit/b.ahk'], []], 'not replayed');
	const alone = await cut(['unit/b.ahk']);
	assert.deepEqual([alone.tests, alone.notRun], [[], ['unit/b.ahk']], 'not told as an abort');
});

test('results that grow keep a process of the suite alive', async (t) => {
	const clock = fakeClock();
	const answer = ({ options, child }) => {
		const tap = hostPath(options.env.ERGOPTI_AHK_RESULTS_FILE);
		for (let at = 0; at < 3; at++) {
			clock.advance(150000, 50000);
			fs.appendFileSync(tap, '# slow\n');
			clock.advance(250);
		}
		child.emit('exit', 0);
	};
	const { world } = await ran(t, [], ['unit/a.ahk'], {
		...{ answer, globals: clock.globals, deadline: Infinity }
	});
	assert.deepEqual(world.stopped, [0], 'it is only stopped once it has ended');
});

test('a file whose process ends before its plan is named', async (t) => {
	const answer = ({ child }) => {
		child.stderr.emit('data', 'does not load');
		child.emit('exit', 2);
	};
	const { tests } = await ran(t, [], ['unit/a.ahk'], { answer });
	assert.deepEqual(states(tests), [['unit/a.ahk', '(whole file)', 'abort']]);
	assert.match(tests[0].detail, /exited 2 .*does not load$/);
});

test('only a runner that says it has nothing to run is believed', async (t) => {
	const says = (tap, status) => (call) => {
		const { options, child } = call;
		fs.writeFileSync(hostPath(options.env.ERGOPTI_AHK_RESULTS_FILE), tap);
		child.emit('exit', status);
	};
	const count = async (tap, status) =>
		(await ran(t, [], ['unit/a.ahk'], { answer: says(tap, status) })).tests.length;
	assert.deepEqual(
		[await count('1..0\n', 1), await count('1..0\n', 5), await count('', 1)],
		[0, 1, 1]
	);
});

test('a copy a dead run left is gone before the tests start', async (t) => {
	const left = '.ergopti_x_child_1_2_3.ahk';
	let seen;
	const { play } = playSuite([one('unit/a.ahk', 'x')]);
	const { suite, session, root } = wineSuite(t, {
		answer(call) {
			seen = fs.existsSync(path.join(call.options.cwd, left));
			play(call);
		}
	});
	const tests = path.join(root, 'tests');
	fs.mkdirSync(tests);
	fs.writeFileSync(path.join(tests, left), '');
	const [desktop] = session.desktops;
	await suite.runFiles(session, desktop, tests, ['unit/a.ahk'], null, LATER);
	assert.equal(seen, false);
});

test('the progress is told every fifth process, or at each one on a terminal', async (t) => {
	const files = Array.from({ length: 6 }, (_, at) => `unit/${at}.ahk`);
	const { world } = await ran(
		t,
		files.map((file) => one(file, 'x')),
		files,
		{ order: { isolate: true } }
	);
	assert.deepEqual(world.console.out, ['  5 tests done, 1 batch(es) waiting']);
});

test('a seed and an explicit order reach the runner', async (t) => {
	const { play, runs } = playSuite([one('unit/a.ahk', 'x'), one('unit/a.ahk', 'y')]);
	const { suite, session, root } = wineSuite(t, { answer: play });
	const run = (only, order) =>
		suite.runFiles(session, session.desktops[0], root, ['unit/a.ahk'], only, LATER, order);
	await run(null, 7);
	assert.equal(runs[0].args.at(-1), '--shuffle=7');
	const listed = await run([{ test: 'y' }, { test: 'x' }], suite.LISTED);
	assert.deepEqual(runs[1].only, ['y', 'x']);
	assert.equal(runs[1].args.at(-1), '--list-order');
	assert.equal(listed.tests.length, 2);
});

test('the end-to-end runner is its own file and takes no list', async (t) => {
	const file = 'e2e/run_e2e.ahk';
	const { play, runs } = playSuite([one(file, 'x')]);
	const { suite, session, root } = wineSuite(t, { answer: play });
	const { tests } = await suite.runFiles(session, session.desktops[0], root, [file], null, LATER);
	assert.equal(runs[0].args[2], 'e2e\\run_e2e.ahk');
	assert.ok(!runs[0].args.some((argument) => argument.startsWith('--files=')));
	assert.equal(tests.length, 1);
});
