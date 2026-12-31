// tools/test/mutation/tools/mutation-in-memory/run.test.js

/**
 * ==============================================================================
 * MODULE: In-Memory Measure Command Tests
 * DESCRIPTION:
 * Runs the whole of in-memory/run.cjs over an invented measure: the options and the
 * lot it hands over, what it prints, and the answers that make it fail.
 *
 * ROOT CAUSE ENCODED:
 * The measure had tests, its command had none: a refuted kill or an unjudged mutant
 * that ends with 0 would let a lot pass for a finished one.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import { REPO, Exit, fakeConsole, fakeFs, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('mutation', 'in-memory', 'run.cjs');
const LOT = 'small.in-memory.json';
const KEPT = path.join(REPO, tool('mutation', 'modules'), LOT);
const LIST = 'equivalents.tsv';
const GOOD = { file: 'a.js', killed: 3, unjudged: 0, wrong: [] };

/** Runs the command and returns all that it did. */
async function command(argv, { summaries = [GOOD], replays = [], files = {}, fails } = {}) {
	const seen = { asked: [], tables: [], signals: {} };
	const over = Promise.withResolvers();
	const process_ = fakeProcess({
		argv: ['node', 'run.cjs', ...argv],
		once: (name, act) => (seen.signals[name] = act)
	});
	Object.defineProperty(process_, 'exitCode', { set: over.resolve });
	const console_ = Object.assign(fakeConsole(), { table: (rows) => seen.tables.push(rows) });
	const lot = JSON.stringify({ lot: 'small', equivalents: LIST });
	load(SCRIPT, {
		process: process_,
		console: console_,
		fakes: {
			fs: fakeFs({ [KEPT]: lot, [path.join(REPO, LIST)]: 'the list', ...files }),
			'./measure.cjs': {
				async measure(given, options) {
					seen.asked.push({ given, options });
					options.log('judging');
					if (fails) throw new Error(fails);
					return { summaries, replays };
				}
			}
		}
	});
	return { status: await over.promise, out: console_.out, err: console_.err, ...seen };
}

test('hands over the lot kept beside the others, with every core', async () => {
	const { status, asked, out, tables } = await command([LOT]);
	assert.equal(status, 0);
	const [{ given, options }] = asked;
	assert.deepEqual([given.lot, given.root, given.equivalents], ['small', REPO, 'the list']);
	assert.ok(given.cache.startsWith(REPO) && given.cache.endsWith(path.join('in-memory', 'small')));
	const { log, ...others } = options;
	assert.deepEqual(others, { workers: os.availableParallelism(), lot: LOT });
	assert.deepEqual(out, ['judging']);
	assert.deepEqual(tables, [[{ file: 'a.js', killed: 3, unjudged: 0 }]]);
});

test('hands over every option, and a lot named by its place', async () => {
	const { asked } = await command(
		['--workers=2', '--sample=5', '--replay=7', '--again', '--report', '--file=page', '/lot.json'],
		{ files: { '/lot.json': JSON.stringify({ lot: 'elsewhere', equivalents: LIST }) } }
	);
	const { log, ...options } = asked[0].options;
	assert.equal(asked[0].given.lot, 'elsewhere');
	assert.deepEqual(options, {
		workers: 2,
		sample: 5,
		replay: 7,
		again: true,
		report: true,
		only: 'page',
		lot: '/lot.json'
	});
});

for (const [name, answer, said] of [
	['a mutant nobody judged', { summaries: [{ ...GOOD, unjudged: 1 }] }, []],
	['a wrong row of the list', { summaries: [GOOD, { ...GOOD, wrong: ['row 4'] }] }, ['row 4']],
	[
		'a kill its replay refutes',
		{ replays: [{ file: 'a.js', replayed: 3, refuted: ['line 9'] }] },
		['a.js: 2 of 3 kills confirmed', '  not a kill: line 9']
	]
])
	test(`fails on ${name}, and says it`, async () => {
		const { status, out } = await command([LOT], answer);
		assert.equal(status, 1);
		assert.deepEqual(out.slice(1), said);
	});

test('passes when every replayed kill is one', async () => {
	const replays = [{ file: 'a.js', replayed: 3, refuted: [] }];
	const { status, out } = await command([LOT], { replays });
	assert.deepEqual([status, out.at(-1)], [0, 'a.js: 3 of 3 kills confirmed']);
});

for (const [argv, reason] of [
	[[], /name a <lot>/],
	[[LOT, 'second'], /unknown argument second/],
	[[LOT, '--workers=0'], /unknown argument --workers=0/],
	[[LOT, '--again=1'], /unknown argument --again=1/],
	[[LOT, '--file'], /unknown argument --file/]
])
	test(`refuses « ${argv.join(' ')} » before it measures`, async () => {
		const { status, asked, err } = await command(argv);
		assert.deepEqual([status, asked], [1, []]);
		assert.match(err.join('\n'), reason);
	});

test('a measure that breaks is a failure, and an end asked from outside leaves by exit', async () => {
	const { status, err, signals } = await command([LOT], { fails: 'no memory' });
	assert.equal(status, 1);
	assert.match(err.join('\n'), /no memory/);
	assert.deepEqual(Object.keys(signals), ['SIGINT', 'SIGTERM']);
	for (const act of Object.values(signals)) assert.throws(act, Exit);
});
