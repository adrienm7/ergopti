// tools/test/mutation/tools/mutation-ahk/lane.test.js

/**
 * ==============================================================================
 * MODULE: The Tests Of A Mutant, And Its Own Processes
 * DESCRIPTION:
 * Which tests the lane gives a mutant, in what order and for how long, what it makes
 * of a test that is red by itself, and that the copy is whole after each run.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import driverTests from '../../../../lib/drivers/driver-tests.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { childFile } from '../../../../mutation/ahk-child.cjs';
import { AhkLane, capStages, stagesOf } from '../../../../mutation/ahk-lane.cjs';
import { listFunctions } from '../../../../mutation/ahk-syntax.cjs';
import { digest } from '../../../../mutation/digest.cjs';
import { skip, withClock, withWine } from './lib/fake-wine.js';
import { saying } from './lib/said.js';
import { inFolder } from './lib/suite.js';

const { runnerPath, testFolders } = driverTests;
const { REPO_ROOT } = repoPaths;
const named = (name, ms = 1) => ({ file: `s/unit/${name}.ahk`, test: name, ms });
const names = (stages) => stages.map((stage) => stage.map(({ test: name }) => name).join('+'));

test('one second of tests judges first, thirty seconds next, the others last', () => {
	const stages = (...times) => names(stagesOf(times.map((ms) => named(String(ms), ms))));
	assert.deepEqual(stages(400, 600, 1), ['1+400', '600']);
	assert.deepEqual(stages(400, 600), ['400+600']);
	assert.deepEqual(stages(1, 1000, 28999), ['1', '1000+28999']);
	assert.deepEqual(stages(1, 1000, 29000), ['1', '1000', '29000']);
});

test('a budget is spent to the millisecond, a free test costs one', () => {
	const capped = (budget, ...times) => {
		const { stages, left } = capStages([times.map((ms, at) => named(`t${at}`, ms))], budget);
		return `${names(stages)} ${left}`;
	};
	assert.equal(capped(100, 60, 40), 't0+t1 0');
	assert.equal(capped(100, 60, 41), 't0 1');
	assert.equal(capped(3, 0, 0, 1), 't0+t1+t2 0');
	assert.equal(capped(2, 0, 0, 1), 't0+t1 1');
});

const SOURCE = 'Top := 5\nOne() => 1\nTwo() => 2\nLoads() => 3\n';
const FUNCTIONS = listFunctions(SOURCE);
const TESTS = Object.fromEntries(['one', 'two', 'both', 'far'].map((name) => [name, named(name)]));
/** The place of a mutant in the source. */
const mutantAt = (text) => ({
	file: 'f.ahk',
	source: SOURCE,
	start: SOURCE.indexOf(text),
	paths: ['f.ahk']
});

/** A lane whose three functions some tests enter. */
function laneOver(more = {}) {
	const { one, two, both } = TESTS;
	return new AhkLane({
		suite: 's',
		cache: new Map(),
		hashes: new Map(),
		sources: new Map([['f.ahk', { functions: FUNCTIONS, ids: [11, 12, 13] }]]),
		coverage: {
			tests: new Map([
				[11, [one, both]],
				[12, [two, both]]
			]),
			loading: new Set([13]),
			once: new Map([[12, new Set([TESTS.far])]]),
			all: Object.values(TESTS),
			noteRed: () => {}
		},
		...more
	});
}

test('a mutant meets the tests of its function, all of them when it loads', () => {
	const lane = laneOver();
	const reached = (text) => names(lane.reaching(mutantAt(text)));
	assert.deepEqual(reached('1'), ['one+both', '']);
	assert.deepEqual(reached('2'), ['two+both', '']);
	assert.deepEqual(reached('3'), ['', 'one+two+both+far']);
	assert.deepEqual(reached('5'), ['one+both+two', 'far'], 'outside every function');
	assert.deepEqual(lane.select([], mutantAt('2')), ['s/unit/both.ahk', 's/unit/two.ahk']);
	const others = lane.select([], mutantAt('5'));
	assert.deepEqual(
		others,
		['both', 'far', 'one', 'two'].map((name) => `s/unit/${name}.ahk`)
	);
	assert.deepEqual(names([lane.once(mutantAt('2'))]), ['far']);
	assert.deepEqual([lane.once(mutantAt('1')), lane.once(mutantAt('5'))], [[], []]);
});

test('the lane loads every source, and names its killers', () => {
	const lane = laneOver();
	assert.deepEqual(lane.loads(['a.ahk', 'b.ahk']), [true, true]);
	assert.equal(lane.namesKillers, true, 'a kill without a name can then be judged again');
});

test('a test file that killed is known where it is now, and nothing is said of one that is gone', () => {
	const here = 's/unit/one.ahk';
	// A test file of this repository that a module keeps, and where it was before.
	const folder = testFolders(REPO_ROOT).find((name) => name.includes('/windows/'));
	const [first] = fs
		.readdirSync(path.join(REPO_ROOT, folder))
		.filter((name) => name.endsWith('.ahk'));
	const now = `${folder}/${first}`;
	const before = runnerPath(now);
	assert.notEqual(now, before);
	const noted = [];
	const lane = laneOver({
		hashes: new Map([here, now].map((file) => [file, 'content'])),
		killStates: (file) => `state of ${file}`,
		states: { shared: () => ['shared'], own: (file) => [file] },
		notes: (file) => noted.push(file)
	});
	const relative = path.posix.relative('s', now);
	for (const [file, place, named] of [
		[here, here, 'unit/one.ahk'],
		[now, now, relative],
		[before, now, relative]
	]) {
		assert.equal(lane.killStateOf(file), `state of ${place}`);
		assert.deepEqual(lane.statementsOf(file), ['shared', named]);
		lane.noteKiller(file);
		assert.equal(noted.pop(), named);
	}
	lane.noteKiller('s/unit/gone.ahk');
	assert.deepEqual(noted, []);
	assert.equal(lane.killStateOf('s/unit/gone.ahk'), undefined);
	assert.equal(lane.statementsOf('s/unit/gone.ahk'), undefined);
});

test('a batch verdict is told as it is, one out of time as not judged', async () => {
	const lane = laneOver();
	lane.batches.settle = async (jobs, record) => {
		record(jobs[0], 'killed', undefined, 'judge', 'named');
		record(jobs[1], 'capped', 3);
	};
	const told = [];
	const jobs = ['1', '5'].map((text) => ({ mutant: mutantAt(text) }));
	await lane.settle(jobs, (job, ...verdict) => told.push([jobs.indexOf(job), ...verdict]), null);
	assert.deepEqual(told, [
		[0, 'killed', undefined, 'judge', 'named'],
		[1, 'not judged', 4]
	]);
});

test('a quick look counts the tests it leaves out', () => {
	const lane = laneOver({ quick: true });
	const mutant = mutantAt('5');
	lane.batches.met.add(mutant);
	const [first, second] = [named('first'), named('second')];
	lane.batches.likeliest = () => [];
	lane.batches.doubts = () => [first, second];
	lane.batches.fitness.count = () => {};
	const planned = () => {
		const { stages, left } = lane.stages(mutant);
		return [names(stages), left];
	};
	assert.deepEqual(planned(), [['first+second'], 1]);
	lane.told.add(second);
	assert.deepEqual(planned(), [['first'], 2]);
});

const PLAY = `const env = (name) => unix(process.env['ERGOPTI_' + name]);
const list = text(given('--list')).split('\\n').filter(Boolean);
fs.appendFileSync('../seen', JSON.stringify([runner, text(given('--files')), list, text(runner)]) + '\\n');
fs.writeFileSync(given('--dump-plan'), list.map((name) => 'g\\tunit/' + name + '.ahk\\t' + name + '\\n').join(''));
const results = (...lines) => fs.writeFileSync(env('AHK_RESULTS_FILE'), lines.join('\\n') + '\\n');
`;

/** Gives some work a lane whose processes play some lines, and what each was asked. */
const launching = (play, work) =>
	withWine(PLAY + play, async (session, folder) => {
		fs.mkdirSync(path.join(folder, 's'));
		const lane = laneOver({
			session,
			roots: [folder],
			runner: { write: (files) => `; ${files}` }
		});
		const seen = () =>
			fs
				.readFileSync(path.join(folder, 'seen'), 'utf8')
				.split('\n')
				.filter(Boolean)
				.map((line) => JSON.parse(line));
		return work(lane, seen, folder);
	});

test('a stage runs its files once in a runner of its own, kept for the next', { skip }, () =>
	launching(`results('ok 1 - two', 'ok 2 - one');`, async (lane, seen, folder) => {
		const stage = [TESTS.two, TESTS.one, { ...TESTS.one, test: 'again' }];
		const files = ['unit/one.ahk', 'unit/two.ahk'];
		const runner = `mutation_${digest(files.join('\n'))}.ahk`;
		await lane.launch(0, stage, { limitMs: 60000 });
		assert.deepEqual(seen(), [
			[runner, `${files.join('\n')}\n`, ['two', 'one', 'again'], `; ${files}`]
		]);
		fs.writeFileSync(path.join(folder, 's', runner), 'kept');
		await lane.launch(0, stage, { limitMs: 60000 });
		assert.equal(seen()[1][3], 'kept');
	})
);

test('a stage is measured once without a mutant, with why each test is red', { skip }, () =>
	launching(
		`results('ok 1 - one', 'not ok 2 - two: gone', 'ok 3 - both # SKIP NOT EXECUTED: no screen');`,
		async (lane, seen) => {
			const stage = [TESTS.one, TESTS.two, TESTS.both, TESTS.far];
			const first = await lane.baseline(0, stage);
			assert.deepEqual([...first.names], ['one']);
			assert.equal(typeof first.ms, 'number');
			assert.equal(first.why.get('two'), ': gone');
			assert.equal(first.why.get('far'), 'unfinished', 'one without a word says how it ended');
			assert.equal(await lane.baseline(0, stage), first);
			assert.equal(seen().length, 1);
			await lane.baseline(0, [{ ...TESTS.one, test: 'one\n' }, TESTS.two]);
			await lane.baseline(0, [{ ...TESTS.one, file: 's/unit/other.ahk' }, TESTS.two]);
			assert.equal(seen().length, 3, 'another stage is another measure');
		}
	)
);

test('a stage without a mutant may take ten minutes', { skip }, () =>
	withClock((clock) =>
		launching(`setTimeout(() => results('ok 1 - one'), 600);`, async (lane) => {
			setTimeout(() => (clock.ms += 600000), 300);
			assert.deepEqual([...(await lane.baseline(0, [TESTS.one])).names], ['one']);
			setTimeout(() => (clock.ms += 600001), 300);
			assert.deepEqual([...(await lane.baseline(0, [TESTS.two])).names], []);
		})
	)
);

/** Judges a mutant over a stage, its runs answering in turn; tells what the lane did. */
async function judged(tests, { baseline, runs = [], budget = 0 }) {
	const reds = [];
	const lane = laneOver({
		budget,
		hashes: new Map(tests.map(({ file }) => [file, 'state'])),
		coverage: { noteRed: (file, name) => reds.push(`${file} ${name}`) }
	});
	const [writes, stages, alone] = [[], [], []];
	lane.reaching = () => [tests, []];
	lane.tree = {
		write: (_worker, paths, text) => writes.push(`${paths} ${text}`),
		mend: () => writes.push('mended')
	};
	lane.baseline = async (_worker, stage) => (
		alone.push(stage.length),
		{
			names: new Set(
				stage.map(({ test: name }) => name).filter((name) => !baseline.includes(name))
			),
			ms: 7,
			why: new Map([['red', 'gone '.repeat(100)]])
		}
	);
	const limits = [];
	lane.launch = async (_worker, stage, { limitMs, watched }) => {
		limits.push(limitMs);
		stages.push(names([stage])[0]);
		const failing = runs.shift();
		return {
			tests: stage.map(({ test: name }) => ({
				test: name,
				status: name === failing ? 'fail' : 'pass'
			})),
			end: watched.has(failing) ? 'failure' : 'exit'
		};
	};
	const mutant = { ...mutantAt('1'), end: SOURCE.indexOf('1') + 1, line: 2, replacement: '9' };
	const { lines, value } = await saying(() => lane.judgeMutant(0, mutant, ['given']));
	return { ...value, alone, lines, reds, stages, writes, limits, told: [...lane.told] };
}

test('a mutant every test lets live survives, and the copy is whole again', async () => {
	const verdict = await judged([TESTS.one], { baseline: [] });
	assert.deepEqual([verdict.state, verdict.tests], ['survived', ['given']]);
	const mutated = SOURCE.replace('1', '9');
	assert.deepEqual(verdict.writes, [`f.ahk ${mutated}`, `f.ahk ${SOURCE}`, 'mended']);
	assert.deepEqual(verdict.limits, [4 * 7 + 15000]);
});

test('a test red without the mutant is named once, and leaves it not judged', async () => {
	const red = named('red');
	const verdict = await judged([red], { baseline: ['red'] });
	assert.deepEqual([verdict.state, verdict.left, verdict.capped], ['not judged', 1, false]);
	assert.deepEqual(verdict.reds, ['s/unit/red.ahk red']);
	assert.deepEqual(verdict.told, [red]);
	assert.deepEqual(verdict.lines, [
		'  windows: s/unit/red.ahk: « red » fails without any mutant and judges nothing: ' +
			'gone '.repeat(60)
	]);
	const lane = laneOver();
	const told = await saying(() => [1, 2].forEach(() => lane.tell([red], new Map())));
	assert.equal(told.lines.length, 1);
});

test('red tests are parted until each stands alone, the others judge', async () => {
	const tests = ['a', 'red', 'b', 'c'].map((name) => named(name));
	const mixed = await judged(tests, { baseline: ['red'] });
	assert.deepEqual([mixed.state, mixed.left, mixed.stages], ['not judged', 1, ['a+red+b+c']]);
	const reds = ['r1', 'r2', 'r3', 'r4', 'r5'].map((name) => named(name));
	const all = await judged(reds, { baseline: ['r1', 'r2', 'r3', 'r4', 'r5'] });
	assert.deepEqual([all.state, all.left, all.stages], ['not judged', 5, []]);
	assert.deepEqual(all.alone, [5, 3, 2, 2, 1, 1, 1, 1, 1], 'halved each time');
});

test('a mutant whose time leaves one test out is not judged for want of time', async () => {
	const verdict = await judged([TESTS.one, named('slow', 900)], { baseline: [], budget: 500 });
	assert.deepEqual([verdict.state, verdict.left, verdict.capped], ['not judged', 1, true]);
});

test('an unstable test is named with the mutant it met, and the others judge', async () => {
	const tests = [TESTS.one, TESTS.two];
	const verdict = await judged(tests, { baseline: [], runs: ['two', 'two', 'two', null] });
	assert.deepEqual([verdict.state, verdict.left], ['not judged', 1]);
	assert.deepEqual(verdict.reds, ['s/unit/two.ahk two']);
	assert.deepEqual(verdict.lines, [
		'  windows: f.ahk:2: « two » fails without the mutant too: an unstable test, no kill'
	]);
	assert.equal(verdict.stages.at(-1), 'one');
	const alone = await judged([TESTS.two], { baseline: [], runs: ['two', 'two', 'two'] });
	assert.deepEqual([alone.state, alone.stages.length], ['not judged', 3], 'no other is left');
});

test('the lane ends with its reports and closes its desktops', async () => {
	const closed = [];
	const lane = laneOver({
		coverage: { red: { lines: () => ['red files'] } },
		session: { dispose: () => closed.push('closed') }
	});
	lane.batches.fitness.summary = () => ['unfit tests'];
	const { lines } = await saying(() => lane.dispose());
	assert.deepEqual([lines, closed], [['unfit tests', 'red files'], ['closed']]);
});

/** Whether a test proves a kill, by what it gives without the mutant and with it, and what ran. */
async function proved({ clean = 'pass', state = 'killed', states = [state], at = '1', roots }) {
	const written = [];
	const told = [];
	const lane = laneOver({
		roots,
		tree: { write: (worker, paths, text) => written.push(text), mend: () => written.push('mended') }
	});
	const asked = [];
	lane.launch = async (worker, stage) => {
		asked.push([worker, names([stage])[0]]);
		return { tests: stage.map(({ test: name }) => ({ test: name, status: clean })), ms: 7 };
	};
	lane.judgeStage = async (worker, stage, expected) => {
		asked.push([
			worker,
			names([stage])[0],
			[...expected.names].join(),
			expected.ms,
			written.at(-1)
		]);
		const child = roots && childFile(roots[worker]);
		told.push(child && fs.existsSync(child) ? fs.readFileSync(child, 'utf8') : null);
		return { state: states.length > 1 ? states.shift() : states[0] };
	};
	const mutant = { ...mutantAt(at), end: SOURCE.indexOf(at) + at.length, replacement: '9' };
	const verdict = await lane.batches.prove(3, mutant, TESTS.one);
	return { verdict, asked, written, told, lane, mutant };
}

test('a batch kill is proved by its test alone, over the changed source', async () => {
	const changed = SOURCE.replace('1', '9');
	const { verdict, asked, written, lane, mutant } = await proved({});
	assert.equal(verdict, true);
	assert.deepEqual(asked, [
		[3, 'one'],
		[3, 'one', 'one', 7, changed]
	]);
	assert.deepEqual(written, [changed, SOURCE, 'mended'], 'the source is put back');
	await lane.batches.prove(3, mutant, TESTS.one);
	assert.equal(asked.length, 3, 'a test shows once that it passes alone');
});

test('a test that passes with the mutant alone, or only judges in company, proves nothing', async () => {
	assert.equal((await proved({ state: 'lost' })).verdict, true, 'red as the process ended');
	for (const state of ['survived', 'timeout'])
		assert.equal((await proved({ state })).verdict, false, state);
	const company = await proved({ clean: 'fail' });
	assert.deepEqual([company.verdict, company.asked.length], [false, 1]);
});

test('the kill a verdict names is proved by that test, and by none that is gone', async () => {
	const lane = laneOver();
	const asked = [];
	lane.prove = async (worker, mutant, test) => asked.push([worker, mutant, test]) > 0;
	const { file, test: name } = TESTS.two;
	assert.equal(await lane.proveKill(2, 'mutant', { file, test: name }), true);
	assert.equal(await lane.proveKill(2, 'mutant', { file, test: 'gone' }), false);
	assert.equal(await lane.proveKill(2, 'mutant', { file: 'gone.ahk', test: name }), false);
	assert.deepEqual(asked, [[2, 'mutant', TESTS.two]]);
});

test('a change that leaves no valid script is proved switched on in the woven source', () =>
	inFolder(async (folder) => {
		const roots = [null, null, null, folder];
		const { verdict, written, told } = await proved({ states: ['invalid', 'killed'], roots });
		assert.equal(verdict, true);
		const [changed, back, , woven, again] = written;
		assert.deepEqual([changed, back, again], [SOURCE.replace('1', '9'), SOURCE, SOURCE]);
		assert.match(woven, /MutationSwitch/);
		assert.equal(told[0], null, 'the changed source stands alone first');
		assert.match(told[1], /static Mutant := 1, Log := ""/);
		assert.deepEqual(fs.readdirSync(folder), [], 'no child is told of it any more');
		const alive = await proved({ states: ['invalid', 'survived'], roots });
		assert.equal(alive.verdict, false);
		// A function's name has no place where it could be switched on.
		const apart = await proved({ state: 'invalid', at: 'Two', roots });
		assert.deepEqual([apart.verdict, apart.told.length], [false, 1]);
	}));
