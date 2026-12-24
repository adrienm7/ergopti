// tools/test/mutation/tools/bench-ai/ai-bench.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Command Line Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/bench.cjs with fake phases, mock and machine: every
 * option, the refusals, the run and its report, the files and the command line.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';
import loader from '../lib/load.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';

const { load, fakeProcess, until } = loader;
const SCRIPT = 'bench/ai-keystroke/bench.cjs';
const APP = { defaults: { llm_active_profile: 'basic', llm_num_predictions: 3, llm_max_words: 7 } };
const STRATEGIES = ['single', 'sequential', 'parallel', 'n', 'branch'];
const bench = load(SCRIPT, { process: fakeProcess({ env: {} }) }).exports;

const DEFAULTS = {
	baseUrl: null,
	model: null,
	label: null,
	apiKey: '',
	api: 'chat',
	profile: 'basic',
	variants: 3,
	replayWords: 7,
	replayStrategy: 'sequential',
	trigger: 'word',
	keyIntervalMs: 180,
	sentencePauseMs: 600,
	phases: ['replay', 'sweep', 'cache'],
	words: [1, 3, 5, 10],
	strategies: STRATEGIES,
	prefixes: 6,
	repeats: 1,
	stop: true,
	extraBody: { chat_template_kwargs: { enable_thinking: false } },
	metricsUrl: null,
	timeoutMs: 60000,
	sentencesFile: repoPaths.abs('ai', 'data/benchmark.json'),
	out: null,
	keepSamples: true,
	mock: null
};

test('the defaults are the application values and the fixed workload', () => {
	assert.deepEqual(bench.PHASES, ['replay', 'sweep', 'cache']);
	assert.deepEqual(bench.defaultOptions(APP), DEFAULTS);
	const keyed = load(SCRIPT, {
		process: fakeProcess({ env: { BENCH_API_KEY: 'secret' } })
	}).exports;
	assert.equal(keyed.defaultOptions(APP).apiKey, 'secret');
	assert.notEqual(bench.defaultOptions(APP).phases, bench.PHASES);
});

test('every option is read into its field', () => {
	const options = bench.parseArgs(
		[
			'--base-url=http://h/v1',
			'--model=m=x',
			'--label=l',
			'--api=completions',
			'--profile=raw',
			'--variants=2',
			'--replay-words=4',
			'--replay-strategy=n',
			'--trigger=letter',
			'--key-interval-ms=90',
			'--phases= sweep , cache,',
			'--words=2,4',
			'--strategies=single,,n',
			'--prefixes=9',
			'--repeats=5',
			'--no-stop',
			'--extra-body={"a":1}',
			'--metrics-url=http://m',
			'--timeout-ms=5',
			'--sentences=s.json',
			'--out=o',
			'--summary-only'
		],
		APP
	);
	assert.deepEqual(options, {
		...DEFAULTS,
		baseUrl: 'http://h/v1',
		model: 'm=x',
		label: 'l',
		api: 'completions',
		profile: 'raw',
		variants: 2,
		replayWords: 4,
		replayStrategy: 'n',
		trigger: 'letter',
		keyIntervalMs: 90,
		phases: ['sweep', 'cache'],
		words: [2, 4],
		strategies: ['single', 'n'],
		prefixes: 9,
		repeats: 5,
		stop: false,
		extraBody: { a: 1 },
		metricsUrl: 'http://m',
		timeoutMs: 5,
		sentencesFile: path.resolve('s.json'),
		out: path.resolve('o'),
		keepSamples: false
	});
	// A flag without a value reads « true ».
	assert.equal(bench.parseArgs(['--model'], APP).model, 'true');
});

test('the mock options turn the mock on and shape it', () => {
	assert.deepEqual(bench.parseArgs(['--mock'], APP).mock, {});
	const all = [
		'--mock-mtp-depth=3',
		'--mock-acceptance=0.5',
		'--mock-decode-ms=2',
		'--mock-prefill-ms=1',
		'--mock-slots=4',
		'--mock-no-n',
		'--mock-no-logprobs'
	];
	assert.equal(bench.parseArgs(all, APP).mock, null);
	assert.deepEqual(bench.parseArgs(['--mock', ...all], APP).mock, {
		mtpDepth: 3,
		mtpAcceptance: 0.5,
		decodeMsPerStep: 2,
		prefillMsPerToken: 1,
		slots: 4,
		supportsN: false,
		supportsLogprobs: false
	});
});

test('anything else is refused', () => {
	for (const arg of ['x', '-model=a', 'a--model=a', '--Model=a', '--model =a'])
		assert.throws(() => bench.parseArgs([arg], APP), { message: `Unexpected argument: ${arg}` });
	assert.throws(() => bench.parseArgs(['--nope=1'], APP), { message: 'Unknown option --nope' });
});

test('an incoherent option set is refused with its reason', () => {
	const valid = { ...DEFAULTS, baseUrl: 'u', model: 'm' };
	bench.validate(valid);
	bench.validate({ ...DEFAULTS, mock: {} });
	bench.validate({
		...valid,
		api: 'completions',
		trigger: 'letter',
		words: [1],
		replayWords: 1,
		variants: 1
	});
	const words = 'word counts are whole numbers from 1';
	for (const [change, message] of [
		[{ baseUrl: null }, '--base-url (or --mock) is required'],
		[{ model: null }, '--model is required'],
		[{ api: 'x' }, '--api is chat or completions'],
		[{ trigger: 'x' }, '--trigger is word or letter'],
		[{ phases: ['replay', 'x'] }, 'Unknown phase: x'],
		[{ strategies: ['x'] }, 'Unknown strategy: x'],
		[{ replayStrategy: 'y' }, 'Unknown strategy: y'],
		[{ words: [1, 0] }, words],
		[{ words: [1.5] }, words],
		[{ replayWords: 0 }, words],
		[{ variants: 0 }, '--variants is a whole number from 1'],
		[{ variants: 2.5 }, '--variants is a whole number from 1']
	])
		assert.throws(
			() => bench.validate({ ...valid, ...change }),
			{ message },
			JSON.stringify(change)
		);
});

/**
 * The benchmark over fake phases.
 * @param {object} t The test.
 * @param {{warm?: object, cpus?: object[], argv?: string[], isMain?: boolean}} [settings]
 */
function harness(
	t,
	{ warm = { error: null }, cpus = [{ model: 'CPU' }], argv = [], isMain = false } = {}
) {
	const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-bench-'));
	t.after(() => fs.rmSync(home, { recursive: true, force: true }));
	const sentences = path.join(home, 's.json');
	fs.writeFileSync(
		sentences,
		JSON.stringify({ sentences: [{ language: 'fr', text: 'abcdefghijklmnopqrstuvwxyz' }] })
	);
	const seen = {
		built: [],
		warm: [],
		phases: [],
		mocks: [],
		closed: 0,
		clock: 1000,
		made: [],
		written: []
	};
	const mock = {
		url: 'http://mock',
		stats: { requests: 7, aborted: 2 },
		close: async () => seen.closed++
	};
	const phase = (name) => async (context) => {
		seen.phases.push([name, context]);
		seen.clock += 1100;
		context.progress(`in ${name}`);
		return { raw: name };
	};
	const stubs = {
		os: {
			...os,
			platform: () => 'plat',
			arch: () => 'arch',
			cpus: () => cpus,
			totalmem: () => 15.6 * 2 ** 30
		},
		perf_hooks: { performance: { now: () => seen.clock } },
		'./lib/app-request.cjs': {
			ROOT: home,
			loadAppConfig: () => APP,
			buildRequest: (app, buffer, options) => {
				seen.built.push([app, buffer, options]);
				return 'warm request';
			}
		},
		'./lib/strategies.cjs': {
			STRATEGIES,
			runStrategy: async (...all) => (seen.warm.push(all), warm)
		},
		'./lib/phases.cjs': {
			replayPhase: phase('replay'),
			sweepPhase: phase('sweep'),
			cachePhase: phase('cache')
		},
		'./lib/mock-server.cjs': { startMock: async (options) => (seen.mocks.push(options), mock) },
		'./lib/report.cjs': {
			summariseSweep: (raw) => `sum ${raw.raw}`,
			summariseCache: (raw) => `sum ${raw.raw}`,
			summariseReplay: (raw) => `sum ${raw.raw}`,
			renderMarkdown: (report) => `md ${report.meta?.label}`
		}
	};
	const proc = fakeProcess({ argv: ['node', 'bench', ...argv], env: {} });
	const errors = [];
	const loaded = () =>
		load(SCRIPT, {
			stubs,
			process: proc,
			isMain,
			globals: { console: { error: (e) => errors.push(e) } }
		});
	const options = (change) => ({
		...DEFAULTS,
		baseUrl: 'http://real/v1',
		model: 'm',
		sentencesFile: sentences,
		...change
	});
	return { seen, mock, home, sentences, proc, loaded, options, errors };
}

test('a run warms up, runs the phases in order and describes the machine', async (t) => {
	const run = harness(t);
	const progress = [];
	const options = run.options({
		apiKey: 'k',
		timeoutMs: 9,
		extraBody: { e: 1 },
		stop: false,
		metricsUrl: 'http://m'
	});
	const before = new Date().toLocaleString('sv-SE', { timeZone: 'Europe/Paris' });
	const report = await run
		.loaded()
		.exports.runBenchmark(options, { progress: (message) => progress.push(message) });
	const after = new Date().toLocaleString('sv-SE', { timeZone: 'Europe/Paris' });
	const target = {
		endpoint: { baseUrl: 'http://real/v1', apiKey: 'k', timeoutMs: 9 },
		api: 'chat',
		model: 'm',
		extraBody: { e: 1 },
		stop: false
	};
	assert.deepEqual(run.seen.built, [
		[
			APP,
			'abcdefghijklmnopqrst',
			{ profile: 'basic', api: 'chat', maxWords: 1, variants: 1, language: 'fr' }
		]
	]);
	assert.deepEqual(run.seen.warm, [[target, 'warm request', 'single']]);
	assert.deepEqual(
		run.seen.phases.map(([name]) => name),
		['sweep', 'cache', 'replay']
	);
	const [, context] = run.seen.phases[0];
	assert.deepEqual(context.run, target);
	assert.equal(context.app, APP);
	assert.deepEqual(context.sentences, [{ language: 'fr', text: 'abcdefghijklmnopqrstuvwxyz' }]);
	assert.deepEqual(context.options, options);
	assert.equal(context.cancelled(), false);
	assert.deepEqual(progress, ['warm-up', 'in sweep', 'in cache', 'in replay']);
	assert.ok(report.meta.startedAt >= before && report.meta.startedAt <= after);
	assert.deepEqual(report, {
		schema: 1,
		meta: {
			label: 'm',
			baseUrl: 'http://real/v1',
			api: 'chat',
			model: 'm',
			profile: 'basic',
			variants: 3,
			trigger: 'word',
			keyIntervalMs: 180,
			replayStrategy: 'sequential',
			replayWords: 7,
			words: [1, 3, 5, 10],
			strategies: STRATEGIES,
			startedAt: report.meta.startedAt,
			durationS: 3,
			host: 'plat arch CPU 16 GB',
			cancelled: false,
			mock: null
		},
		summary: { sweep: 'sum sweep', cache: 'sum cache', replay: 'sum replay' },
		samples: { sweep: { raw: 'sweep' }, cache: { raw: 'cache' }, replay: { raw: 'replay' } }
	});
	assert.equal(run.seen.mocks.length, 0);
	assert.equal(run.seen.closed, 0);
});

test('with the mock the run targets it, reports it and closes it', async (t) => {
	const run = harness(t, { cpus: [] });
	const options = run.options({
		mock: { slots: 2 },
		baseUrl: null,
		model: null,
		phases: ['cache'],
		keepSamples: false,
		label: null
	});
	const report = await run.loaded().exports.runBenchmark(options);
	assert.deepEqual(run.seen.mocks, [{ slots: 2 }]);
	assert.equal(run.seen.closed, 1);
	const [, context] = run.seen.phases[0];
	assert.equal(context.run.endpoint.baseUrl, 'http://mock/v1');
	assert.equal(context.run.model, 'mock');
	assert.equal(context.options.metricsUrl, 'http://mock/metrics');
	assert.equal(context.cancelled(), false);
	context.progress('unheard');
	assert.equal(report.meta.label, 'mock');
	assert.equal(report.meta.baseUrl, 'http://mock/v1');
	assert.equal(report.meta.host, 'plat arch  16 GB');
	assert.deepEqual(report.meta.mock, { slots: 2, requests: 7, aborted: 2 });
	assert.deepEqual(report.summary, { cache: 'sum cache' });
	assert.equal('samples' in report, false);
	const labelled = await run.loaded().exports.runBenchmark({ ...options, label: 'mine' });
	assert.equal(labelled.meta.label, 'mine');
});

test('each phase runs only when asked and not cancelled', async (t) => {
	for (const name of ['sweep', 'cache', 'replay']) {
		const run = harness(t);
		await run.loaded().exports.runBenchmark(run.options({ phases: [name] }));
		assert.deepEqual(
			run.seen.phases.map(([phase]) => phase),
			[name]
		);
		const stopped = harness(t);
		const report = await stopped
			.loaded()
			.exports.runBenchmark(stopped.options({ phases: [name] }), { cancelled: () => true });
		assert.deepEqual(stopped.seen.phases, []);
		assert.equal(report.meta.cancelled, true);
		assert.deepEqual(report.summary, {});
	}
});

test('the default strategies are a copy of the known ones', (t) => {
	const own = harness(t).loaded().exports.defaultOptions(APP).strategies;
	own.push('x');
	assert.equal(STRATEGIES.length, 5);
});

test('a failed warm-up stops the run and closes the mock', async (t) => {
	const run = harness(t, { warm: { error: 'down' } });
	await assert.rejects(run.loaded().exports.runBenchmark(run.options({ mock: {} })), {
		message: 'warm-up request failed: down'
	});
	assert.equal(run.seen.closed, 1);
	assert.equal(run.seen.phases.length, 0);
	await assert.rejects(run.loaded().exports.runBenchmark(run.options({ api: 'x' })), /--api/);
});

test('the report is written as tabbed JSON and Markdown', (t) => {
	const run = harness(t);
	const folder = path.join(run.home, 'a', 'b');
	const report = { meta: { label: 'z' } };
	const written = run.loaded().exports.writeReport(report, folder);
	assert.deepEqual(written, {
		json: path.join(folder, 'report.json'),
		markdown: path.join(folder, 'report.md')
	});
	assert.equal(fs.readFileSync(written.json, 'utf8'), '{\n\t"meta": {\n\t\t"label": "z"\n\t}\n}\n');
	assert.equal(fs.readFileSync(written.markdown, 'utf8'), 'md z\n');
	run.loaded().exports.writeReport(report, folder);
});

test('the command writes under .bench-runtimes and prints the report', async (t) => {
	const run = harness(t, {
		argv: ['--base-url=http://x', '--model=a', '--label=Un nom/é.v-1', '--phases=cache']
	});
	await run.loaded().main();
	const [stamp] = fs.readdirSync(path.join(run.home, '.bench-runtimes', 'reports'));
	assert.match(stamp, /^\d{4}-\d\d-\d\d-\d\d-\d\d-\d\d-Un_nom_\.v-1$/);
	const folder = path.join(run.home, '.bench-runtimes', 'reports', stamp);
	assert.deepEqual(run.proc.out, [
		`md Un nom/é.v-1\n\nWritten ${path.join(folder, 'report.json')}\nWritten ${path.join(folder, 'report.md')}\n`
	]);
	assert.equal(run.proc.err[0], `\r${'warm-up'.padEnd(60)}`);
	assert.equal(run.proc.err.at(-1), '\n');
	const written = JSON.parse(fs.readFileSync(path.join(folder, 'report.json'), 'utf8'));
	assert.equal(written.meta.cancelled, false);
	assert.deepEqual(written.summary, { cache: 'sum cache' });
});

test('an output folder is used as given, and SIGINT cancels after the request', async (t) => {
	const run = harness(t);
	const out = path.join(run.home, 'out');
	run.proc.argv = [
		'node',
		'bench',
		'--base-url=u',
		'--model=a',
		`--sentences=${run.sentences}`,
		`--out=${out}`
	];
	run.proc.on = (name, handler) => {
		run.proc.handlers[name] = handler;
		handler();
	};
	await run.loaded().main();
	assert.deepEqual(Object.keys(run.proc.handlers), ['SIGINT']);
	assert.equal(run.proc.err[0], '\nStopping after the request in flight…\n');
	assert.equal(run.seen.phases.length, 0);
	assert.equal(
		JSON.parse(fs.readFileSync(path.join(out, 'report.json'), 'utf8')).meta.cancelled,
		true
	);
});

test('run as a script, an error is written with its stack and fails the process', async (t) => {
	const bad = harness(t, { argv: ['zz'], isMain: true });
	bad.loaded();
	await until(() => bad.proc.exitCode === 1);
	assert.match(bad.proc.err[0], /^\nError: Unexpected argument: zz\n {4}at [^]*\n$/);
	const idle = harness(t, { argv: ['zz'] });
	idle.loaded();
	await new Promise((resolve) => setTimeout(resolve, 5));
	assert.deepEqual(idle.proc.err, []);
});
