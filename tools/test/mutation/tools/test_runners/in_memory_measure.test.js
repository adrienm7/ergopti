// tools/test/mutation/tools/test_runners/in_memory_measure.test.js

/**
 * ==============================================================================
 * MODULE: The In-Memory Measure Of A Lot
 * DESCRIPTION:
 * What a measure keeps from the run before, what it asks again, and the rows that
 * keep a source from being done; and one mutant run in processes of its own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';
import { temporary } from './lib/wine_suite.js';

const HEADING = 'file\tline\toperator\toccurrence\toriginal\treplacement\treason';
const mutant = (line, replacement = 'b') => ({
	...{ line, start: line, end: line + 1, reach: line },
	...{ operator: 'letter', original: 'a', replacement }
});

/** A lot of one source with its tests, on a disk of its own. */
function lotOf(t, { mode = 'memory', tests = 'test', mutants = 3, equivalents = [] } = {}) {
	const root = temporary(t);
	const files = { 'app/page.js': 'aaaaaaaa', 'tests/b.test.js': 'two', 'tests/a.test.cjs': 'one' };
	files['tests/helper.md'] = 'test';
	files['alone.test.mjs'] = 'three';
	for (const [name, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
		fs.writeFileSync(path.join(root, name), text);
	}
	return {
		root,
		cache: path.join(root, 'cache'),
		expand: (name) => name.replace('{app}', 'app'),
		tests: ['tests', 'alone.test.mjs'],
		sources: [{ file: '{app}/page.js', mode, tests }],
		equivalents: [HEADING, ...equivalents].join('\n'),
		mutants: Array.from({ length: mutants }, (_, at) => mutant(at + 1))
	};
}

/** Measures a lot whose judges answer as told: by line, a verdict. */
async function measured(
	lot,
	options = {},
	{ verdicts = {}, reds = () => true, trace, random } = {}
) {
	const did = [];
	const logged = [];
	const judge = (kind) => async (given, mutants) => {
		did.push([kind, mutants.map(({ line }) => line)]);
		for (const one of mutants) if (verdicts[one.line]) given.keep(one, verdicts[one.line]);
	};
	const workers = [];
	const { measure } = load(tool('mutation', 'in-memory', 'measure.cjs'), {
		globals: random && { Math: Object.assign(Object.create(Math), { random, floor: Math.floor }) },
		fakes: {
			fs,
			'../mutants.cjs': { applyMutant: (text, one) => `${text}:${one.line}` },
			'../node-mutants.cjs': { listNodeMutants: () => lot.mutants },
			'./fresh.cjs': {
				async runFresh(source, text, tests) {
					did.push(['fresh', source, text, tests]);
					return { red: reds(text) };
				}
			},
			'./judge.cjs': {
				each: async (items, lanes, job) => {
					did.push(['each', lanes.length]);
					for (const item of items) await job(item);
				},
				fileOf: (id) => id.slice(0, id.indexOf('::')),
				judgeFresh: judge('judge fresh'),
				SharedJudge: class {
					constructor(given) {
						this.given = given;
						did.push(['shared', given.first, given.workers.length, [...given.cases]]);
					}
					judge(mutants) {
						return judge('judge')(this.given, mutants);
					}
				}
			},
			'./pool.cjs': {
				trace: async (source, name) => {
					did.push(['trace', source, name]);
					return (
						trace?.(name) ?? [{ traced: `${name}::it works`, ms: 5, red: '', ranges: [[0, 1]] }]
					);
				},
				Worker: class {
					constructor(spec, timeOf) {
						this.state = 'new';
						workers.push({ spec, timeOf, worker: this });
					}
					async open() {
						this.state = 'open';
					}
					close() {
						this.state = 'closed';
					}
				}
			}
		}
	}).exports;
	const given = { workers: 2, log: (line) => logged.push(line), ...options };
	return { ...(await measure(lot, given)), did, logged, workers };
}
const kinds = ({ did }, kind) => did.filter(([name]) => name === kind);
const TESTS = ['tests/a.test.cjs', 'tests/b.test.js', 'alone.test.mjs'];
const killed = (name = TESTS[0]) => ({ state: 'killed', by: `${name}::it works` });
const alive = { state: 'survived' };
const row = (line, number = 1) => `{app}/page.js\t${line}\tletter\t${number}\ta\tb\twhy`;
const named = (line) => `{app}/page.js\t${line}\tletter\ta\tb\t1`;

test('a source is measured by its tests, each traced once', async (t) => {
	const lot = lotOf(t);
	const first = await measured(lot, {}, { verdicts: { 1: killed(), 2: alive } });
	const source = { root: lot.root, file: 'app/page.js' };
	assert.deepEqual(
		kinds(first, 'trace').map(([, ...given]) => given),
		TESTS.map((name) => [source, name])
	);
	const [[, tried, count, cases]] = kinds(first, 'shared');
	assert.deepEqual([tried, count], [25, 2]);
	assert.deepEqual(
		cases,
		['one', 'two', 'three'].map((text, at) => [
			`${TESTS[at]}::it works`,
			{ name: 'it works', text, ms: 5, ranges: [[0, 1]] }
		])
	);
	assert.deepEqual(first.logged, ['{app}/page.js: 3 mutants to judge', 'tracing 3 test files']);
	assert.deepEqual(
		first.workers.map(({ spec, timeOf, worker }) => [
			spec,
			timeOf(`${TESTS[1]}::it works`),
			worker.state
		]),
		Array(2).fill([{ ...source, tests: TESTS }, 5, 'closed'])
	);
	assert.deepEqual(first.summaries, [
		{
			...{ file: '{app}/page.js', mutants: 3, killed: 1, equivalent: 0, open: 1, unjudged: 1 },
			wrong: [`open: ${named(2)}`]
		}
	]);
	assert.deepEqual(first.replays, []);
	assert.deepEqual(fs.readdirSync(path.join(lot.cache, 'app__page.js')).sort(), [
		'trace.jsonl',
		'verdicts.jsonl'
	]);
});

test('the next run asks only what a changed test may answer otherwise', async (t) => {
	const lot = lotOf(t);
	const verdicts = { 1: killed(TESTS[0]), 2: killed(TESTS[1]), 3: alive };
	await measured(lot, {}, { verdicts });
	const same = await measured(lot);
	assert.deepEqual([same.did, same.logged], [[], []]);
	fs.writeFileSync(path.join(lot.root, TESTS[1]), 'changed');
	const next = await measured(lot, { first: 3 }, { verdicts });
	assert.deepEqual(
		kinds(next, 'trace').map(([, , name]) => name),
		[TESTS[1]]
	);
	assert.deepEqual(next.logged, ['{app}/page.js: 2 mutants to judge', 'tracing 1 test files']);
	assert.deepEqual(kinds(next, 'judge')[0][1].sort(), [2, 3], 'a survivor rests on every test');
	assert.equal(kinds(next, 'shared')[0][1], 3);
	lot.mutants.push(mutant(4));
	const more = await measured(lot);
	assert.deepEqual([kinds(more, 'trace'), kinds(more, 'judge')], [[], [['judge', [4]]]]);
	assert.deepEqual(more.logged, ['{app}/page.js: 1 mutants to judge']);
	const again = await measured(lot, { again: true });
	assert.equal(kinds(again, 'judge')[0][1].length, 4);
});

test('a source whose tests load it once is judged by new processes', async (t) => {
	const lot = lotOf(t, { mode: 'fresh' });
	const world = await measured(lot, { again: true }, { verdicts: { 1: { ...killed(), by: 'x' } } });
	assert.deepEqual(kinds(world, 'judge fresh').length, 1);
	assert.deepEqual([kinds(world, 'trace'), kinds(world, 'shared')], [[], []]);
	fs.writeFileSync(path.join(lot.root, TESTS[2]), 'changed');
	const next = await measured(lot);
	assert.equal(kinds(next, 'judge fresh')[0][1].length, 3, 'such a kill rests on every test');
});

test('a test red without a mutant, or a pattern that names none, stops the measure', async (t) => {
	const trace = (name) => [{ traced: `${name}::x`, ms: 1, red: 'why', ranges: [] }];
	await assert.rejects(measured(lotOf(t), {}, { trace }), {
		message: `${TESTS[0]}::x: red without a mutant (why)`
	});
	await assert.rejects(measured(lotOf(t, { tests: 'nothing' })), {
		message: 'no test file matches nothing'
	});
	await assert.rejects(measured(lotOf(t, { mode: 'other' })), {
		message: '{app}/page.js: the mode is memory or fresh'
	});
	const one = await measured(lotOf(t, { tests: 'alone' }));
	assert.equal(kinds(one, 'trace').length, 1);
});

test('some mutants may be drawn at random, each once', async (t) => {
	const lot = lotOf(t, { mutants: 4 });
	const world = await measured(lot, { sample: 3 }, { random: () => 0.5 });
	assert.deepEqual(kinds(world, 'judge')[0][1], [3, 2, 4]);
});

test('a report judges nothing, and names what is open or listed wrongly', async (t) => {
	const lot = lotOf(t, { mutants: 5, equivalents: [row(1), row(2), row(9), row(3)] });
	const invalid = { state: 'invalid' };
	await measured(lot, {}, { verdicts: { 1: killed(), 2: alive, 3: invalid, 4: alive } });
	const { did, summaries } = await measured(lot, { report: true });
	assert.deepEqual(did, []);
	assert.deepEqual(summaries, [
		{
			...{ file: '{app}/page.js', mutants: 5, killed: 1, equivalent: 1, open: 1, unjudged: 1 },
			wrong: [
				`listed as equivalent, killed: ${named(1)}`,
				`open: ${named(4)}`,
				`listed as equivalent, no such mutant: ${named(9)}`
			]
		}
	]);
	const other = {
		...lot,
		equivalents: [HEADING, row(9).replace('page.js', 'other.js')].join('\n')
	};
	const [{ wrong }] = (await measured(other, { report: true })).summaries;
	assert.ok(
		!wrong.some((line) => line.includes('no such mutant')),
		'another source is not this one'
	);
});

test('kills are asked for again in new processes, on the file that killed', async (t) => {
	const verdicts = { 1: killed(TESTS[1]), 2: alive, 3: killed(TESTS[0]) };
	const lot = lotOf(t);
	await measured(lot, {}, { verdicts });
	const options = { report: true, replay: 5 };
	const { did, replays } = await measured(lot, options, {
		reds: (text) => text.endsWith(':1'),
		random: () => 0
	});
	const source = { root: lot.root, file: 'app/page.js' };
	assert.deepEqual(did, [
		['each', 2],
		['fresh', source, 'aaaaaaaa:1', [TESTS[1]]],
		['fresh', source, 'aaaaaaaa:3', [TESTS[0]]]
	]);
	assert.deepEqual(replays, [{ file: '{app}/page.js', replayed: 2, refuted: ['line 3: a -> b'] }]);
	const fresh = lotOf(t, { mode: 'fresh' });
	await measured(fresh, {}, { verdicts: { 1: { state: 'killed', by: 'x' } } });
	const all = await measured(fresh, options);
	assert.deepEqual(kinds(all, 'fresh')[0][3], TESTS);
	assert.deepEqual(all.replays[0].refuted, []);
});

/** Loads the runs of new processes, with a node the test plays. */
function fresh() {
	const spawned = [];
	const timers = [];
	const stopped = [];
	const heard = {};
	const process_ = fakeProcess({
		env: { KEPT: '1', NODE_TEST_CONTEXT: 'child' },
		on: (event, told) => (heard[event] = told)
	});
	const { runFresh } = load(tool('mutation', 'in-memory', 'fresh.cjs'), {
		process: process_,
		globals: {
			setTimeout: (job, ms) => timers.push([job, ms]),
			clearTimeout: (timer) => (timers[timer - 1] = null)
		},
		fakes: {
			fs,
			child_process: {
				spawn(command, args, options) {
					const child = new EventEmitter();
					child.pid = 40 + spawned.length;
					child.stdout = new EventEmitter();
					const text = options.env.ERGOPTI_IN_MEMORY_TEXT;
					spawned.push({
						command,
						args,
						options,
						child,
						text,
						served: fs.readFileSync(text, 'utf8')
					});
					return child;
				}
			},
			'../process-tree.cjs': { stopTree: (pid) => stopped.push(pid) }
		}
	}).exports;
	return { runFresh, spawned, timers, stopped, heard };
}

test('one mutant runs under node:test with its text served, and leaves nothing', async () => {
	const { runFresh, spawned, timers, stopped, heard } = fresh();
	const run = runFresh({ root: '/root', file: 'a.js' }, 'mutated', ['t.js', 'u.js']);
	const [{ command, args, options, child, text, served }] = spawned;
	assert.deepEqual(
		[command, ...args],
		['/bin/node', '--test', '--test-reporter=tap', 't.js', 'u.js']
	);
	assert.equal(served, 'mutated');
	assert.deepEqual(options, {
		cwd: '/root',
		detached: true,
		stdio: ['ignore', 'pipe', 'ignore'],
		env: {
			KEPT: '1',
			NODE_OPTIONS: `--require ${JSON.stringify(path.join(REPO, tool('mutation', 'in-memory', 'hook.cjs')))}`,
			ERGOPTI_IN_MEMORY_FILE: path.join('/root', 'a.js'),
			ERGOPTI_IN_MEMORY_TEXT: text
		}
	});
	const folder = path.dirname(text);
	assert.equal(path.dirname(folder), os.tmpdir());
	assert.match(path.basename(folder), /^ergopti-in-memory-/);
	const [[limit, ms]] = timers;
	assert.equal(ms, 180000);
	heard.exit();
	assert.deepEqual(stopped, [40], 'the end of this program ends it');
	limit();
	assert.deepEqual(stopped, [40, 40]);
	child.stdout.emit('data', 'ok 1 - fine\n    not ok 2 - ');
	child.stdout.emit('data', 'deep one\nnot ok 3 - file\n');
	child.emit('close', 1, null);
	assert.deepEqual(await run, { red: true, by: 'deep one' });
	assert.equal(fs.existsSync(folder), false);
	assert.deepEqual(timers, [null]);
	heard.exit();
	assert.equal(stopped.length, 2, 'one that ended is not stopped');
});

test('a run says how it ended when no test is named, and a node that cannot start is an error', async () => {
	const ends = async (...end) => {
		const { runFresh, spawned, timers } = fresh();
		const run = runFresh({ root: '/', file: 'a' }, '', ['t'], 9);
		assert.equal(timers[0][1], 9);
		spawned[0].child.emit('close', ...end);
		return run;
	};
	assert.deepEqual(await ends(0, null), { red: false, by: 'ended by 0' });
	assert.deepEqual(await ends(3, null), { red: true, by: 'ended by 3' });
	assert.deepEqual(await ends(null, 'SIGKILL'), { red: true, by: 'ended by SIGKILL' });
	const first = fresh();
	const named_ = first.runFresh({ root: '/', file: 'a' }, '', ['t']);
	first.spawned[0].child.stdout.emit('data', 'not ok 1 - the first line\n');
	first.spawned[0].child.emit('close', 1, null);
	assert.equal((await named_).by, 'the first line');
	const { runFresh, spawned, timers } = fresh();
	const run = runFresh({ root: '/', file: 'a' }, '', ['t']);
	spawned[0].child.emit('error', new Error('ENOENT'));
	await assert.rejects(run, /ENOENT/);
	assert.deepEqual(timers, [null]);
	fs.rmSync(path.dirname(spawned[0].text), { recursive: true });
});
