// tools/test/mutation/tools/test_runners/in_memory_worker.test.js

/**
 * ==============================================================================
 * MODULE: The Shared Process Of The In-Memory Measure
 * DESCRIPTION:
 * Which text a test evaluates, what makes a case red, and when a red is sure: the
 * same case green on the original text, and an error that was its own.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';
import { fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

const SCRIPT = tool('mutation', 'in-memory', 'worker.cjs');
const ORIGINAL = 'let page = 1;';
const TARGET = path.join('/root', 'page.js');
const turn = () => new Promise((resolve) => setImmediate(resolve));

/** The functions of vm, each answering what it was given. */
function playedVm() {
	const made = [];
	class Script {
		constructor(code, options) {
			made.push([code, options]);
			Object.assign(this, { code, options });
			for (const name of ['runInContext', 'runInNewContext', 'runInThisContext'])
				this[name] = (...given) => [name, this.code, this.options, ...given];
		}
	}
	const of =
		(name) =>
		(code, ...rest) => [name, code, ...rest];
	return {
		made,
		RealScript: Script,
		Script,
		runInContext: of('context'),
		runInNewContext: of('new'),
		runInThisContext: of('this')
	};
}

/**
 * Starts a worker whose test files are functions given node:test and vm.
 * @param {Record<string, function(Function, object): void>} files By name.
 */
async function worker(files, { trace, inspector, now } = {}) {
	const sent = [];
	const heard = {};
	const exits = [];
	const vm = playedVm();
	const Module = { _load: (...given) => ['loaded', ...given] };
	const fakes = {
		fs: {
			readFileSync(name, encoding) {
				assert.deepEqual([name, encoding], [TARGET, 'utf8']);
				return ORIGINAL;
			}
		},
		module: Module,
		vm,
		'node:inspector/promises': inspector
	};
	for (const [name, body] of Object.entries(files))
		Object.defineProperty(fakes, path.join('/root', name), {
			get: () => body(Module._load('node:test'), vm)
		});
	const spec = { root: '/root', file: 'page.js', tests: Object.keys(files), trace };
	const process_ = fakeProcess({
		env: { ERGOPTI_IN_MEMORY_SPEC: JSON.stringify(spec) },
		on: (event, told) => (heard[event] = told),
		send(message, done) {
			sent.push(message);
			setImmediate(done);
		},
		exit: (code) => exits.push(code),
		memoryUsage: () => ({ rss: 7 })
	});
	const console_ = { ...fakeConsole(), error: (error) => exits.push(error.message) };
	load(SCRIPT, {
		process: process_,
		console: console_,
		fakes,
		globals: now && { performance: { now } }
	});
	for (let count = 0; count < 80; count++) await turn();
	const ask = async (question) => {
		sent.length = 0;
		await heard.message(question);
		return sent;
	};
	return { sent, heard, exits, vm, Module, ask };
}
const answer = (more) => ({ red: [], sure: true, rss: 7, ...more });

test('each case is kept under its file and its name, once', async () => {
	const ready = await worker({
		'a.js': (it) => (it('one', () => {}), it.test('two', { timeout: 1 }, () => {})),
		'b.js': (it) => it('one', () => {})
	});
	assert.deepEqual([ready.sent, ready.exits], [[{ ready: true }], []]);
	assert.deepEqual(ready.Module._load('node:fs', 'parent', false), [
		'loaded',
		'node:fs',
		'parent',
		false
	]);
	const bare = 'a.js: a case needs a name and a body to be judged in memory';
	for (const [body, said] of [
		[(it) => it(() => {}), bare],
		[(it) => it('one'), bare],
		[(it) => it('one', {}), bare],
		[(it) => it(4, () => {}), bare],
		[
			(it) => (it('one', () => {}), it('one', () => {})),
			'a.js::one: two cases of one name cannot be told apart'
		]
	]) {
		const { sent, exits } = await worker({ 'a.js': body });
		assert.deepEqual([sent, exits], [[], [said, 2]]);
	}
});

test('a text that starts with the source is evaluated with the text asked for', async () => {
	const seen = [];
	const { ask } = await worker({
		'a.js': (it, vm) =>
			it('one', () => {
				seen.push(
					vm.runInContext(`${ORIGINAL} more`, 'ctx', { timeout: 1 }),
					vm.runInNewContext(ORIGINAL, 'ctx'),
					vm.runInThisContext(ORIGINAL, 'name.js'),
					vm.runInContext('other', 'ctx', 'o'),
					vm.runInThisContext(4)
				);
			})
	});
	await ask({ text: 'mutated', ids: ['a.js::one'] });
	const filename = TARGET;
	assert.deepEqual(seen, [
		['context', 'mutated more', 'ctx', { timeout: 1, filename }],
		['new', 'mutated', 'ctx', { filename }],
		['this', 'mutated', { filename }],
		['context', 'other', 'ctx', 'o'],
		['this', 4]
	]);
});

test('a script a harness keeps is compiled again when the text changes, and only then', async () => {
	const seen = [];
	let script;
	const { ask, vm } = await worker({
		'a.js'(it, played) {
			script = new played.Script(`${ORIGINAL}//`, { lineOffset: 1 });
			it('one', () => {
				seen.push(
					script.runInContext('ctx', 1),
					script.runInNewContext(),
					script.runInThisContext()
				);
			});
		}
	});
	assert.deepEqual(vm.made, [], 'nothing is compiled before it runs');
	await ask({ text: 'first', ids: ['a.js::one'] });
	await ask({ text: 'second', ids: ['a.js::one'] });
	const options = { lineOffset: 1, filename: TARGET };
	const of = (code) => [
		['runInContext', code, options, 'ctx', 1],
		['runInNewContext', code, options],
		['runInThisContext', code, options]
	];
	assert.deepEqual(seen, [...of('first//'), ...of('second//')]);
	assert.deepEqual(vm.made, [
		['first//', options],
		['second//', options]
	]);
	const other = new vm.Script('other', 'o');
	assert.ok(other instanceof vm.RealScript);
	assert.deepEqual([other.code, other.options], ['other', 'o']);
});

/** A worker of cases that see the text; each body may read text(). */
const cases = (bodies) =>
	worker({
		'a.js'(it, vm) {
			const text = () => vm.runInThisContext(ORIGINAL)[1];
			for (const [name, body] of Object.entries(bodies)) it(name, (given) => body(text(), given));
		}
	});
const id = (name) => `a.js::${name}`;
const start = (name) => ({ start: id(name) });
const reds = (text) => {
	if (text === 'bad') throw new Error('red');
};

test('the first red case is run again without the mutant, which makes it sure', async () => {
	const ran = [];
	const { ask } = await cases({
		green: (text) => void ran.push(['green', text]),
		red: (text) => (ran.push(['red', text]), reds(text)),
		after: () => ran.push(['after'])
	});
	const question = { text: 'bad', ids: [id('green'), id('red'), id('after')] };
	assert.deepEqual(await ask(question), [
		start('green'),
		start('red'),
		start('red'),
		answer({ red: [id('red')] })
	]);
	assert.deepEqual(ran, [
		['green', 'bad'],
		['red', 'bad'],
		['red', ORIGINAL]
	]);
	assert.deepEqual(await ask({ ...question, text: 'fine' }), [
		start('green'),
		start('red'),
		start('after'),
		answer()
	]);
});

test('a case is announced before it runs', async () => {
	const order = [];
	const world = await cases({ one: () => order.push('ran') });
	const asked = world.heard.message({ text: 'x', ids: [id('one')] });
	assert.deepEqual([world.sent.at(-1), order], [start('one'), []]);
	await asked;
	assert.deepEqual(order, ['ran']);
	const all = world.heard.message({ text: 'x', ids: [id('one')], all: true });
	assert.equal(order.length, 1, 'a survey announces it too');
	await all;
	assert.equal(order.length, 2);
});

test('a case red without the mutant, or by an error not its own, is no sure kill', async () => {
	const last = async (bodies) => {
		const world = await cases(bodies(() => world.heard));
		return (await world.ask({ text: 'bad', ids: [id('one')] })).at(-1);
	};
	const unsure = answer({ red: [id('one')], sure: false });
	assert.deepEqual(
		await last(() => ({
			one() {
				throw new Error('always');
			}
		})),
		unsure
	);
	const stray = (event, error) => (heard) => ({
		one: (text) => void (text === 'bad' && heard()[event](error))
	});
	assert.deepEqual(await last(stray('uncaughtException', new Error('late'))), unsure);
	assert.deepEqual(await last(stray('unhandledRejection', new Error('late'))), unsure);
	assert.deepEqual(await last(stray('unhandledRejection', undefined)), unsure);
	const own = (heard) => ({
		one(text) {
			if (text !== 'bad') return;
			heard().uncaughtException(new Error('late'));
			throw new Error('own');
		}
	});
	assert.deepEqual(await last(own), answer({ red: [id('one')] }), 'its own error is sure');
});

test('an error of the two next turns is still the error of the case', async () => {
	for (const turns of [1, 2]) {
		const world = await cases({
			one(text) {
				const later = (left) =>
					setImmediate(() =>
						left > 1 ? later(left - 1) : world.heard.uncaughtException(new Error('late'))
					);
				if (text === 'bad') later(turns);
			},
			two: () => {}
		});
		const said = await world.ask({ text: 'bad', ids: [id('one'), id('two')] });
		assert.deepEqual(said.at(-1), answer({ red: [id('one')], sure: false }), `${turns} turns`);
		assert.deepEqual((await world.ask({ text: 'ok', ids: [id('one')] })).at(-1), answer());
	}
});

test('what throws nothing is red too, and what a case leaves for its end runs', async () => {
	const ended = [];
	const world = await cases({
		empty: (text) => (text === 'bad' ? Promise.reject(undefined) : undefined),
		leaves(text, context) {
			assert.equal(context.name, id('leaves'));
			context.diagnostic('x');
			context.after(async () => {
				await turn();
				ended.push(text);
				if (text === 'bad') throw new Error('left');
			});
			context.after(() => ended.push('second'));
		}
	});
	const sure = async (name) => (await world.ask({ text: 'bad', ids: [id(name)] })).at(-1);
	assert.deepEqual(await sure('empty'), answer({ red: [id('empty')] }));
	assert.deepEqual(await sure('leaves'), answer({ red: [id('leaves')] }));
	assert.deepEqual(ended, ['bad', 'second', ORIGINAL, 'second']);
});

test('a survey gives every red case', async () => {
	const { ask } = await cases({ one: reds, two: () => {}, three: reds });
	const ids = ['one', 'two', 'three'].map(id);
	assert.deepEqual(await ask({ text: 'bad', ids, all: true }), [
		...ids.map((name) => ({ start: name })),
		answer({ red: [ids[0], ids[2]] })
	]);
});

test('a trace says what each case executes, inner blocks over outer ones', async () => {
	const range = (count, startOffset, endOffset) => ({ count, startOffset, endOffset });
	const posted = [];
	const covered = [
		[],
		[
			{ url: TARGET, functions: [{ ranges: [range(1, 0, 13), range(0, 4, 6)] }] },
			{ url: `file://${TARGET}`, functions: [{ ranges: [range(2, 4, 5)] }] },
			{ url: '/root/other.js', functions: [{ ranges: [range(1, 0, 13)] }] }
		],
		[],
		[{ url: TARGET, functions: [{ ranges: [range(1, 2, 3)] }, { ranges: [range(3, 7, 9)] }] }]
	];
	class Session {
		connect() {
			posted.push(['connect']);
		}
		async post(...given) {
			posted.push(given);
			return given[0].endsWith('takePreciseCoverage') ? { result: covered.shift() } : {};
		}
	}
	let time = 0;
	const { sent, exits } = await worker(
		{
			'a.js'(it) {
				it('one', () => {});
				it('two', () => {
					throw new Error('red');
				});
			}
		},
		{ trace: true, inspector: { Session }, now: () => (time += 5) }
	);
	assert.deepEqual(sent, [
		{
			traced: id('one'),
			ms: 5,
			red: '',
			ranges: [
				[0, 5],
				[6, 13]
			]
		},
		{
			traced: id('two'),
			ms: 5,
			red: 'red',
			ranges: [
				[2, 3],
				[7, 9]
			]
		},
		{ done: true }
	]);
	assert.deepEqual(exits, [0]);
	assert.deepEqual(posted.slice(0, 3), [
		['connect'],
		['Profiler.enable'],
		['Profiler.startPreciseCoverage', { callCount: true, detailed: true }]
	]);
});
