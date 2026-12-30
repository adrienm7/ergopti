// tools/test/mutation/tools/test_runners/in_memory_parts.test.js

/**
 * ==============================================================================
 * MODULE: The Parts Of The In-Memory Mutation Measure
 * DESCRIPTION:
 * What is kept between two runs, which case is asked first, how a worker that
 * hangs or dies is replaced, and the exit status of the command.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import test from 'node:test';
import { REPO, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const require = createRequire(import.meta.url);
const part = (name) => tool('mutation', 'in-memory', name);
const {
	Journal,
	Verdicts,
	digest,
	namesOf,
	readEquivalents
} = require('../../../../mutation/in-memory/store.cjs');
const { Ranking } = require('../../../../mutation/in-memory/rank.cjs');
const HEADING = 'file\tline\toperator\toccurrence\toriginal\treplacement\treason';

test('a journal keeps whole rows, and forgets one cut short', (t) => {
	const file = path.join(temporary(t), 'deep', 'journal');
	const journal = new Journal(file);
	assert.deepEqual(journal.rows(), []);
	journal.add([{ a: 1 }, { b: 'x\ny' }]);
	journal.add([{ c: 3 }]);
	fs.appendFileSync(file, '{"cut":');
	assert.deepEqual(new Journal(file).rows(), [{ a: 1 }, { b: 'x\ny' }, { c: 3 }]);
});

test('a verdict holds while the source and the tests it rests on are the same', (t) => {
	const file = path.join(temporary(t), 'verdicts');
	const open = (text, state) => new Verdicts(file, text, ({ by }) => state[by] ?? 'all');
	const mutant = { start: 1, end: 2, replacement: 'x', line: 7 };
	const verdicts = open('text', { one: 'v1' });
	assert.equal(verdicts.of(mutant), null);
	verdicts.keep(mutant, { state: 'killed', by: 'one' });
	const row = { key: `${digest('text')}:1:2:x`, line: 7, state: 'killed', by: 'one', tests: 'v1' };
	assert.deepEqual(verdicts.of(mutant), row);
	assert.deepEqual(open('text', { one: 'v1' }).of(mutant), row, 'the next run reads it');
	assert.equal(open('text', { one: 'v2' }).of(mutant), null, 'another test asks again');
	assert.equal(open('other', { one: 'v1' }).of(mutant), null, 'another source too');
	for (const change of [{ start: 0 }, { end: 3 }, { replacement: 'y' }])
		assert.equal(verdicts.of({ ...mutant, ...change }), null);
	assert.match(digest('text'), /^[0-9a-f]{16}$/);
});

test('mutants that look alike are told apart by their place among them', () => {
	const mutant = { line: 3, operator: 'string', original: 'a\t\\b\n', replacement: 'c' };
	assert.deepEqual(namesOf('f.js', [mutant, { ...mutant, replacement: '\n\n' }, mutant]), [
		'f.js\t3\tstring\ta\\t\\\\b\\n\tc\t1',
		'f.js\t3\tstring\ta\\t\\\\b\\n\t\\n\\n\t1',
		'f.js\t3\tstring\ta\\t\\\\b\\n\tc\t2'
	]);
});

test('the equivalents are read by the name of their mutant, each once and with a reason', () => {
	const row = 'f.js\t3\tnumber\t2\t0\t1\twhy';
	assert.deepEqual(
		[...readEquivalents(`${HEADING}\n${row}\n\n`)],
		[['f.js\t3\tnumber\t0\t1\t2', 'why']]
	);
	assert.deepEqual([...readEquivalents(HEADING)], []);
	assert.throws(() => readEquivalents(row), {
		message: 'the equivalents need file, line, operator, occurrence, original, replacement, reason'
	});
	assert.throws(() => readEquivalents(`${HEADING}\nf.js\t3\tnumber\t2\t0\t1`), {
		message: 'an equivalent without a reason: f.js\t3\tnumber\t2\t0\t1'
	});
	assert.throws(() => readEquivalents(`${HEADING}\n${row}\n${row}`), {
		message: `an equivalent listed twice: ${row}`
	});
});

/** A ranking over some cases, all as slow unless told. */
function ranking(source, cases) {
	return new Ranking(
		source,
		new Map(
			Object.entries(cases).map(([id, { ms = 100, ...more }]) => [
				id,
				{ name: id, text: `test('${id}', () => {});`, ms, ...more }
			])
		)
	);
}
const lines = (count, words = {}) =>
	Array.from({ length: count }, (_, at) => words[at + 1] ?? 'x').join('\n');

test('the case that speaks of the line is asked first', () => {
	const cases = {
		a: { text: "test('a', () => openWindow());" },
		b: { text: "test('b', () => { closeButton(); });" },
		c: { text: "test('c', () => { anything(); });" }
	};
	const source = lines(40, { 5: 'const closeButton = 1;', 40: 'openWindow()' });
	assert.equal(ranking(source, cases).order(5, ['a', 'b', 'c'])[0], 'b');
	assert.equal(
		ranking(source, cases).order(28, ['c', 'b', 'a'])[0],
		'a',
		'twelve lines around count'
	);
	assert.deepEqual(
		ranking(source, cases).order(27, ['c', 'b', 'a']),
		['c', 'b', 'a'],
		'the thirteenth does not'
	);
	assert.equal(ranking(source, cases).order(17, ['c', 'a', 'b'])[0], 'b');
	assert.deepEqual(ranking(source, cases).order(18, ['c', 'a', 'b']), ['c', 'a', 'b']);
});

test('a word every case holds says nothing, and a long case is not favored for its words', () => {
	const shared = {
		a: { text: "test('a', () => { save(); });" },
		b: { text: "test('b', () => { save(); });" }
	};
	assert.deepEqual(ranking('save', shared).order(1, ['b', 'a']), ['b', 'a']);
	const long = {
		a: { text: "test('a', () => { save(one, two, three, four, five); });" },
		b: { text: "test('b', () => { save(); });" },
		c: {}
	};
	assert.equal(ranking('save', long).order(1, ['a', 'b', 'c'])[0], 'b');
});

test('the words of a case are those of its own part of the file', () => {
	const text =
		"const page = 1;\ntest('it\\'s open', () => { opening(); });\ntest('closed', () => { closing(); });\n";
	const cases = { "it's open": { text }, closed: { text } };
	assert.equal(ranking('closing', cases).order(1, ["it's open", 'closed'])[0], 'closed');
	assert.equal(ranking('opening', cases).order(1, ['closed', "it's open"])[0], "it's open");
	const unnamed = { one: { name: 'not there', text: 'rareWord()' }, two: {} };
	assert.equal(
		ranking('rare', unnamed).order(1, ['two', 'one'])[0],
		'one',
		'a case that is not found is its whole file'
	);
});

test('a case that killed near the line is asked first, the nearest before', () => {
	const cases = { a: {}, b: {}, c: {} };
	const world = ranking(lines(200), cases);
	world.record(100, 'c');
	world.record(110, 'b');
	assert.deepEqual(world.order(101, ['a', 'b', 'c']), ['c', 'b', 'a']);
	assert.deepEqual(world.order(109, ['a', 'c', 'b']), ['b', 'c', 'a']);
	assert.deepEqual(
		world.order(41, ['a', 'b', 'c']),
		['c', 'a', 'b'],
		'sixty lines away is not near'
	);
	world.record(95, 'b');
	world.record(96, 'b');
	world.record(97, 'b');
	assert.equal(world.order(98, ['a', 'c', 'b'])[0], 'b', 'each kill counts');
});

test('a slow case waits, a quick one no less than its start', () => {
	const cases = { slow: { ms: 9000 }, quick: { ms: 1 }, middling: { ms: 400 } };
	assert.deepEqual(ranking('x', cases).order(1, ['slow', 'middling', 'quick']), [
		'middling',
		'quick',
		'slow'
	]);
});

/** Loads the pool with children the test plays. */
function pool() {
	const forks = [];
	const { exports } = load(part('pool.cjs'), {
		process: fakeProcess({ env: { KEPT: '1' } }),
		fakes: {
			child_process: {
				fork(file, args, options) {
					const child = new EventEmitter();
					child.sent = [];
					child.killed = [];
					child.send = (message) => child.sent.push(message);
					child.kill = (signal) => child.killed.push(signal);
					forks.push({ file, args, options, child });
					return child;
				}
			}
		}
	});
	return { ...exports, forks, last: () => forks.at(-1).child };
}

test('a trace is the rows its process says until it is done', async () => {
	const { trace, forks, last } = pool();
	const traced = trace({ root: '/root', file: 'a.js' }, 't.js');
	const [{ file, args, options }] = forks;
	assert.deepEqual([file, args], [path.join(REPO, part('worker.cjs')), []]);
	const { env, ...rest } = options;
	assert.deepEqual(rest, {
		cwd: '/root',
		execArgv: ['--max-old-space-size=2200'],
		stdio: ['ignore', 'ignore', 'inherit', 'ipc']
	});
	assert.equal(env.KEPT, '1');
	assert.deepEqual(JSON.parse(env.ERGOPTI_IN_MEMORY_SPEC), {
		root: '/root',
		file: 'a.js',
		tests: ['t.js'],
		trace: true
	});
	last().emit('message', { traced: 'one' });
	last().emit('message', { traced: 'two' });
	last().emit('message', { done: true });
	assert.deepEqual(await traced, [{ traced: 'one' }, { traced: 'two' }]);
	assert.deepEqual(last().killed, ['SIGKILL']);
	const broken = trace({ root: '/' }, 't.js');
	last().emit('exit', 3);
	await assert.rejects(broken, { message: 't.js: its trace ended with 3' });
});

/** An opened worker whose cases take this long. */
async function opened(ms = 10) {
	const world = pool();
	const worker = new world.Worker({ root: '/', tests: [] }, () => ms);
	const opening = worker.open();
	world.last().emit('message', { ready: true });
	await opening;
	return { worker, ...world };
}

test('a worker that cannot load its tests says so', async () => {
	const { Worker, last } = pool();
	const opening = new Worker({ root: '/' }, () => 1).open();
	last().emit('exit', 2);
	await assert.rejects(opening, { message: 'a worker ended with 2' });
});

test('an answer is given back, and its process kept while it is small', async () => {
	const { worker, forks, last } = await opened();
	const question = { text: 'x', ids: ['a', 'b'] };
	const asked = worker.ask(question);
	assert.deepEqual(last().sent, [question]);
	last().emit('message', { start: 'a' });
	last().emit('message', { red: ['a'], sure: true, rss: 1.2e9 });
	assert.deepEqual(await asked, { ended: null, red: ['a'], sure: true, rss: 1.2e9 });
	assert.deepEqual([forks.length, last().killed], [1, []]);
	const large = worker.ask(question);
	const first = last();
	first.emit('message', { red: [], sure: true, rss: 1.2e9 + 1 });
	await new Promise((resolve) => setImmediate(resolve));
	last().emit('message', { ready: true });
	assert.deepEqual((await large).red, []);
	assert.deepEqual([forks.length, first.killed], [2, ['SIGKILL']]);
	worker.close();
	assert.deepEqual(last().killed, ['SIGKILL']);
});

test('a process that dies blames the case it ran, unsurely', async () => {
	const { worker, last, forks } = await opened();
	for (const [starts, blamed] of [
		[[], 'a'],
		[['a', 'b'], 'b']
	]) {
		const asked = worker.ask({ text: 'x', ids: ['a', 'b'] });
		for (const start of starts) last().emit('message', { start });
		last().emit('exit', 1);
		await new Promise((resolve) => setImmediate(resolve));
		last().emit('message', { ready: true });
		assert.deepEqual(await asked, { ended: blamed, red: [blamed], sure: false });
	}
	assert.equal(forks.length, 3);
});

for (const [what, ms, limit] of [
	['quick', 10, 12000],
	['slow', 5000, 20000]
])
	test(`a ${what} case that hangs is given ${limit} ms from its start`, async (t) => {
		t.mock.timers.enable({ apis: ['setTimeout'] });
		const { worker, last } = await opened(ms);
		let answer;
		worker.wait({ text: 'x', ids: ['a', 'b'] }).then((given) => (answer = given));
		const turn = () => new Promise((resolve) => setImmediate(resolve));
		last().emit('message', { start: 'a' });
		t.mock.timers.tick(limit - 1);
		last().emit('message', { start: 'b' });
		t.mock.timers.tick(limit - 1);
		await turn();
		assert.equal(answer, undefined);
		t.mock.timers.tick(1);
		await turn();
		assert.deepEqual(answer, { ended: 'b', red: ['b'], sure: false });
	});

/** Runs the command over a measure that answers this. */
async function command(args, { summaries = [], replays = [], fails, lot = {} } = {}) {
	const asked = [];
	const signals = new Map();
	const errors = [];
	const tables = [];
	const exits = [];
	const process_ = fakeProcess({
		argv: ['node', 'run.cjs', ...args],
		once: (name, job) => signals.set(name, job),
		exit: (code) => exits.push(code)
	});
	const console_ = Object.assign(fakeConsole(), {
		error: (error) => errors.push(error.message),
		table: (rows) => tables.push(rows)
	});
	const reads = [];
	load(part('run.cjs'), {
		process: process_,
		console: console_,
		fakes: {
			os: { availableParallelism: () => 5 },
			fs: {
				existsSync: (name) => name === '/here/lot.json',
				readFileSync(name) {
					reads.push(name);
					return name.endsWith('.json')
						? JSON.stringify({ lot: 'small', equivalents: '{tools}/list.tsv', ...lot })
						: 'the list';
				}
			},
			'./measure.cjs': {
				async measure(...given) {
					asked.push(given);
					given[1].log('a line');
					if (fails) throw fails;
					return { summaries, replays };
				}
			}
		}
	});
	await new Promise((resolve) => setImmediate(resolve));
	return {
		asked,
		reads,
		signals,
		errors,
		tables,
		exits,
		code: process_.exitCode,
		out: console_.out
	};
}
const DONE = { file: 'a', killed: 2, unjudged: 0, wrong: [] };

test('a lot that is done ends with 0, and nothing less', async () => {
	const { asked, reads, code, tables, out } = await command(['lot.json'], {
		summaries: [DONE],
		replays: [{ file: 'a', replayed: 3, refuted: [] }]
	});
	assert.equal(code, 0);
	assert.deepEqual(reads, [
		path.join(REPO, tool('mutation', 'modules', 'lot.json')),
		path.join(REPO, tool('list.tsv'))
	]);
	const [{ expand, ...lot }, { log, ...options }] = asked[0];
	assert.equal(expand('{tools}/x'), tool('x'));
	assert.equal(typeof log, 'function');
	assert.deepEqual(lot, {
		lot: 'small',
		root: REPO,
		cache: path.join(REPO, '.mutation-cache', 'in-memory', 'small'),
		equivalents: 'the list'
	});
	assert.deepEqual(options, { workers: 5, lot: 'lot.json' });
	assert.deepEqual(tables, [[{ file: 'a', killed: 2, unjudged: 0 }]]);
	assert.deepEqual(out, ['a line', 'a: 3 of 3 kills confirmed']);
	const wrong = await command(['lot.json'], { summaries: [DONE, { ...DONE, wrong: ['open: x'] }] });
	assert.deepEqual([wrong.code, wrong.out], [1, ['a line', 'open: x']]);
	assert.equal((await command(['lot.json'], { summaries: [{ ...DONE, unjudged: 1 }] })).code, 1);
	const refuted = await command(['lot.json'], {
		summaries: [DONE],
		replays: [{ file: 'a', replayed: 3, refuted: ['line 2'] }]
	});
	assert.deepEqual(
		[refuted.code, refuted.out.slice(1)],
		[1, ['a: 2 of 3 kills confirmed', '  not a kill: line 2']]
	);
	const failed = await command(['lot.json'], { fails: new Error('why') });
	assert.deepEqual([failed.code, failed.errors], [1, ['why']]);
});

test('the command line names one lot, and its options', async () => {
	const { asked, reads } = await command([
		'--workers=2',
		'/here/lot.json',
		'--again',
		'--report',
		'--sample=10',
		'--replay=3',
		'--file=page'
	]);
	const { log, ...options } = asked[0][1];
	assert.ok(log);
	assert.deepEqual(options, {
		workers: 2,
		lot: '/here/lot.json',
		again: true,
		report: true,
		sample: 10,
		replay: 3,
		only: 'page'
	});
	assert.equal(reads[0], '/here/lot.json');
	for (const [args, said] of [
		[[], 'name a <lot>.in-memory.json'],
		[['a', 'b'], 'unknown argument b'],
		[['a', '--again=1'], 'unknown argument --again=1'],
		[['a', '--workers=0'], 'unknown argument --workers=0'],
		[['a', '--workers=1x'], 'unknown argument --workers=1x'],
		[['a', '--workers=x1'], 'unknown argument --workers=x1'],
		[['a', '--file='], 'unknown argument --file='],
		[['a', '--other'], 'unknown argument --other'],
		[['a', '--file'], 'unknown argument --file']
	]) {
		const { code, errors } = await command(args);
		assert.deepEqual([code, errors], [1, [said]]);
	}
});

test('an end asked for from outside goes through the end of the process', async () => {
	const { signals, exits } = await command(['lot.json']);
	assert.deepEqual([...signals.keys()], ['SIGINT', 'SIGTERM']);
	for (const job of signals.values()) job();
	assert.deepEqual(exits, [1, 1]);
});

test('the text of a run takes the place of the source, and of no other file', () => {
	const served = Buffer.from('the mutated text é');
	const run = (env) => {
		const real = (name, ...rest) => (name === '/text' ? served : `real ${name} ${rest}`);
		const files = { readFileSync: real };
		load(part('hook.cjs'), { process: fakeProcess({ env }), fakes: { fs: files } });
		return {
			read: (...given) => files.readFileSync(...given),
			untouched: files.readFileSync === real
		};
	};
	const { read } = run({ ERGOPTI_IN_MEMORY_FILE: '/a.js', ERGOPTI_IN_MEMORY_TEXT: '/text' });
	assert.equal(read('/a.js', 'utf8'), served.toString());
	assert.equal(read('/a.js', { encoding: 'latin1' }), served.toString('latin1'));
	for (const options of [undefined, null, {}]) assert.deepEqual(read('/a.js', options), served);
	assert.notEqual(read('/a.js'), served, 'a caller may change its own copy');
	assert.equal(read({ toString: () => '/a.js' }, 'utf8'), served.toString());
	assert.equal(read('/b.js', 'utf8'), 'real /b.js utf8');
	assert.equal(run({}).untouched, true);
});
