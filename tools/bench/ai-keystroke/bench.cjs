#!/usr/bin/env node
// tools/bench/ai-keystroke/bench.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Command Line
 * DESCRIPTION:
 * Drives any OpenAI-compatible endpoint (MTPLX, Ollama /v1, llama.cpp server,
 * mlx_lm.server, a remote API) with the prediction workload of the drivers and
 * writes report.json and report.md. --mock starts the deterministic mock server
 * instead, so CI checks the tool without a model.
 *
 * FEATURES & RATIONALE:
 * 1. The requests are the app's (lib/app-request.cjs reads the shared data),
 *    so a result says what the app would see with that backend.
 * 2. Phases are independent (--phases=replay,sweep,cache): the sweep answers
 *    "how does latency grow with the continuation length and the number of
 *    variants", the replay "what does a typist see", the cache "does the
 *    server reuse the prefill of the previous trigger".
 * 3. runBenchmark() is the library entry point; hooks report progress and
 *    stop a run between requests.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { performance } = require('perf_hooks');
const { loadAppConfig, buildRequest, ROOT } = require('./lib/app-request.cjs');
const { STRATEGIES, runStrategy } = require('./lib/strategies.cjs');
const { replayPhase, sweepPhase, cachePhase } = require('./lib/phases.cjs');
const { startMock } = require('./lib/mock-server.cjs');
const Report = require('./lib/report.cjs');

const PHASES = ['replay', 'sweep', 'cache'];

/**
 * The default options, the app's values where the app has one.
 * @param {object} app loadAppConfig() result.
 * @returns {object}
 */
function defaultOptions(app) {
	return {
		baseUrl: null,
		model: null,
		label: null,
		apiKey: process.env.BENCH_API_KEY || '',
		api: 'chat',
		profile: app.defaults.llm_active_profile,
		variants: app.defaults.llm_num_predictions,
		replayWords: app.defaults.llm_max_words,
		replayStrategy: 'sequential',
		trigger: 'word',
		keyIntervalMs: 180,
		sentencePauseMs: 600,
		phases: PHASES.slice(),
		words: [1, 3, 5, 10],
		strategies: STRATEGIES.slice(),
		prefixes: 6,
		repeats: 1,
		stop: true,
		extraBody: { chat_template_kwargs: { enable_thinking: false } },
		metricsUrl: null,
		timeoutMs: 60000,
		// One workload for this tool and the in-app benchmark (Debug > Tests)
		sentencesFile: repoPaths.abs('ai', 'data/benchmark.json'),
		out: null,
		keepSamples: true,
		mock: null
	};
}

/**
 * Parses --key=value arguments into options.
 * @param {string[]} argv Arguments after the script.
 * @param {object} app loadAppConfig() result.
 * @returns {object}
 */
function parseArgs(argv, app) {
	const options = defaultOptions(app);
	const list = (value) =>
		value
			.split(',')
			.map((item) => item.trim())
			.filter(Boolean);
	const numbers = (value) => list(value).map(Number);
	const mock = {};
	for (const arg of argv) {
		const match = /^--([a-z0-9-]+)(?:=(.*))?$/.exec(arg);
		if (!match) throw new Error(`Unexpected argument: ${arg}`);
		const [, key, raw] = match;
		const value = raw ?? 'true';
		switch (key) {
			case 'base-url':
				options.baseUrl = value;
				break;
			case 'model':
				options.model = value;
				break;
			case 'label':
				options.label = value;
				break;
			case 'api':
				options.api = value;
				break;
			case 'profile':
				options.profile = value;
				break;
			case 'variants':
				options.variants = Number(value);
				break;
			case 'replay-words':
				options.replayWords = Number(value);
				break;
			case 'replay-strategy':
				options.replayStrategy = value;
				break;
			case 'trigger':
				options.trigger = value;
				break;
			case 'key-interval-ms':
				options.keyIntervalMs = Number(value);
				break;
			case 'phases':
				options.phases = list(value);
				break;
			case 'words':
				options.words = numbers(value);
				break;
			case 'strategies':
				options.strategies = list(value);
				break;
			case 'prefixes':
				options.prefixes = Number(value);
				break;
			case 'repeats':
				options.repeats = Number(value);
				break;
			case 'no-stop':
				options.stop = false;
				break;
			case 'extra-body':
				options.extraBody = JSON.parse(value);
				break;
			case 'metrics-url':
				options.metricsUrl = value;
				break;
			case 'timeout-ms':
				options.timeoutMs = Number(value);
				break;
			case 'sentences':
				options.sentencesFile = path.resolve(value);
				break;
			case 'out':
				options.out = path.resolve(value);
				break;
			case 'summary-only':
				options.keepSamples = false;
				break;
			case 'mock':
				options.mock = mock;
				break;
			case 'mock-mtp-depth':
				mock.mtpDepth = Number(value);
				break;
			case 'mock-acceptance':
				mock.mtpAcceptance = Number(value);
				break;
			case 'mock-decode-ms':
				mock.decodeMsPerStep = Number(value);
				break;
			case 'mock-prefill-ms':
				mock.prefillMsPerToken = Number(value);
				break;
			case 'mock-slots':
				mock.slots = Number(value);
				break;
			case 'mock-no-n':
				mock.supportsN = false;
				break;
			case 'mock-no-logprobs':
				mock.supportsLogprobs = false;
				break;
			default:
				throw new Error(`Unknown option --${key}`);
		}
	}
	return options;
}

/**
 * Rejects an incoherent option set before any request is sent.
 * @param {object} options
 */
function validate(options) {
	if (!options.mock && !options.baseUrl) throw new Error('--base-url (or --mock) is required');
	if (!options.mock && !options.model) throw new Error('--model is required');
	if (!['chat', 'completions'].includes(options.api))
		throw new Error('--api is chat or completions');
	if (!['word', 'letter'].includes(options.trigger)) throw new Error('--trigger is word or letter');
	for (const phase of options.phases)
		if (!PHASES.includes(phase)) throw new Error(`Unknown phase: ${phase}`);
	for (const strategy of [...options.strategies, options.replayStrategy])
		if (!STRATEGIES.includes(strategy)) throw new Error(`Unknown strategy: ${strategy}`);
	for (const words of [...options.words, options.replayWords])
		if (!Number.isInteger(words) || words < 1)
			throw new Error('word counts are whole numbers from 1');
	if (!Number.isInteger(options.variants) || options.variants < 1)
		throw new Error('--variants is a whole number from 1');
}

/**
 * The wall-clock time in Paris, the maintainer's time zone.
 * @returns {string}
 */
function parisNow() {
	return new Date().toLocaleString('sv-SE', { timeZone: 'Europe/Paris' });
}

/**
 * Runs the benchmark.
 * @param {object} options parseArgs() result.
 * @param {object} [hooks] { progress(message), cancelled() }.
 * @returns {Promise<object>} The report.
 */
async function runBenchmark(options, hooks = {}) {
	validate(options);
	const app = loadAppConfig();
	const progress = hooks.progress || (() => {});
	const cancelled = hooks.cancelled || (() => false);
	const mock = options.mock ? await startMock(options.mock) : null;
	const started = performance.now();
	const startedAt = parisNow();
	try {
		const baseUrl = mock ? `${mock.url}/v1` : options.baseUrl;
		const run = {
			endpoint: { baseUrl, apiKey: options.apiKey, timeoutMs: options.timeoutMs },
			api: options.api,
			model: options.model || 'mock',
			extraBody: options.extraBody,
			stop: options.stop
		};
		const metricsUrl = mock ? `${mock.url}/metrics` : options.metricsUrl;
		const sentences = JSON.parse(fs.readFileSync(options.sentencesFile, 'utf8')).sentences;
		const context = {
			run,
			app,
			sentences,
			options: { ...options, metricsUrl },
			progress,
			cancelled
		};
		// Warm-up: load the model and its weights before anything is timed
		progress('warm-up');
		const warm = await runStrategy(
			run,
			buildRequest(app, sentences[0].text.slice(0, 20), {
				profile: options.profile,
				api: options.api,
				maxWords: 1,
				variants: 1,
				language: sentences[0].language
			}),
			'single'
		);
		if (warm.error) throw new Error(`warm-up request failed: ${warm.error}`);
		const raw = {};
		const summary = {};
		if (options.phases.includes('sweep') && !cancelled()) {
			raw.sweep = await sweepPhase(context);
			summary.sweep = Report.summariseSweep(raw.sweep);
		}
		if (options.phases.includes('cache') && !cancelled()) {
			raw.cache = await cachePhase(context);
			summary.cache = Report.summariseCache(raw.cache);
		}
		if (options.phases.includes('replay') && !cancelled()) {
			raw.replay = await replayPhase(context);
			summary.replay = Report.summariseReplay(raw.replay);
		}
		const report = {
			schema: 1,
			meta: {
				label: options.label || (mock ? 'mock' : options.model),
				baseUrl,
				api: options.api,
				model: run.model,
				profile: options.profile,
				variants: options.variants,
				trigger: options.trigger,
				keyIntervalMs: options.keyIntervalMs,
				replayStrategy: options.replayStrategy,
				replayWords: options.replayWords,
				words: options.words,
				strategies: options.strategies,
				startedAt,
				durationS: Math.round((performance.now() - started) / 1000),
				host: `${os.platform()} ${os.arch()} ${os.cpus()[0]?.model || ''} ${Math.round(os.totalmem() / 2 ** 30)} GB`.trim(),
				cancelled: cancelled(),
				mock: mock
					? { ...options.mock, requests: mock.stats.requests, aborted: mock.stats.aborted }
					: null
			},
			summary
		};
		if (options.keepSamples) report.samples = raw;
		return report;
	} finally {
		if (mock) await mock.close();
	}
}

/**
 * Writes report.json and report.md into a folder.
 * @param {object} report runBenchmark() result.
 * @param {string} folder Output folder (created).
 * @returns {{json: string, markdown: string}}
 */
function writeReport(report, folder) {
	fs.mkdirSync(folder, { recursive: true });
	const json = path.join(folder, 'report.json');
	const markdown = path.join(folder, 'report.md');
	fs.writeFileSync(json, `${JSON.stringify(report, null, '\t')}\n`);
	fs.writeFileSync(markdown, `${Report.renderMarkdown(report)}\n`);
	return { json, markdown };
}

/**
 * Command-line entry.
 */
async function main() {
	const app = loadAppConfig();
	const options = parseArgs(process.argv.slice(2), app);
	let interrupted = false;
	process.on('SIGINT', () => {
		interrupted = true;
		process.stderr.write('\nStopping after the request in flight…\n');
	});
	const report = await runBenchmark(options, {
		progress: (message) => process.stderr.write(`\r${message.padEnd(60)}`),
		cancelled: () => interrupted
	});
	process.stderr.write('\n');
	const stamp = report.meta.startedAt.replace(/[: ]/g, '-');
	const folder =
		options.out ||
		path.join(
			ROOT,
			'.bench-runtimes',
			'reports',
			`${stamp}-${report.meta.label.replace(/[^\w.-]+/g, '_')}`
		);
	const written = writeReport(report, folder);
	process.stdout.write(
		`${Report.renderMarkdown(report)}\n\nWritten ${written.json}\nWritten ${written.markdown}\n`
	);
}

if (require.main === module)
	main().catch((error) => {
		process.stderr.write(`\n${error.stack || error}\n`);
		process.exitCode = 1;
	});

module.exports = { parseArgs, defaultOptions, runBenchmark, writeReport, validate, PHASES };
