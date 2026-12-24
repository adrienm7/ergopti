// tools/test/mutation/tools/bench-ai/ai-phases.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Workload Phase Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/lib/phases.cjs with a virtual clock and fake
 * requests: the word triggers, the sampled prefixes, the replay's cadence and
 * aborts, the sweep cells and the cache probes.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load } = loader;
const SCRIPT = 'bench/ai-keystroke/lib/phases.cjs';

/**
 * The phases over fake requests and a clock that only sleeping advances.
 * @param {(call: object) => object} [answer] The result of one request.
 */
function phases(answer = () => ({}), temperatures = null) {
	const world = { clock: 500, sleeps: [], calls: [], built: [], scrapes: [], events: [] };
	const api = load(SCRIPT, {
		stubs: {
			perf_hooks: { performance: { now: () => world.clock } },
			'./app-request.cjs': {
				buildRequest: (app, buffer, options) => {
					const request = {
						app,
						buffer,
						options,
						maxTokens: options.maxWords * 10,
						temperatures:
							temperatures?.slice() ?? Array.from({ length: options.variants }, (_, i) => i / 10)
					};
					world.built.push(request);
					return request;
				}
			},
			'./strategies.cjs': {
				runStrategy: (run, request, strategy, signal) => {
					const call = {
						run,
						request,
						strategy,
						signal,
						at: world.clock,
						maxTokens: request.maxTokens
					};
					world.calls.push(call);
					world.events.push(`run ${strategy}`);
					return Promise.resolve(answer(call, world.calls.length - 1));
				}
			},
			'./client.cjs': {
				scrapeMetrics: async (url) => {
					world.events.push('scrape');
					world.scrapes.push(url);
					return { n: world.scrapes.length };
				},
				specDelta: (before, after) => ({ delta: [before.n, after.n] })
			}
		},
		globals: {
			setTimeout: (resolve, ms) => {
				world.sleeps.push(ms);
				world.clock += ms;
				setImmediate(resolve);
			}
		}
	}).exports;
	return { ...api, world };
}

test('a word ends on a space after a non-space', () => {
	const { endsWord } = phases();
	assert.equal(endsWord('ab', ' '), true);
	assert.equal(endsWord('ab', '\n'), true);
	assert.equal(endsWord('ab ', ' '), false);
	assert.equal(endsWord('', ' '), false);
	assert.equal(endsWord('ab', 'c'), false);
});

test('the prefixes are the text up to each space that ends a word', () => {
	const { wordPrefixes } = phases();
	assert.deepEqual(wordPrefixes(' ab  c d'), [' ab ', ' ab  c ']);
	assert.deepEqual(wordPrefixes('a b'), ['a ']);
	assert.deepEqual(wordPrefixes(''), []);
});

test('sampled prefixes are spread across sentences with their neighbours', () => {
	const { samplePrefixes } = phases();
	const sentences = [
		{ language: 'fr', text: 'un deux  trois ' },
		{ language: 'en', text: 'a b c d' }
	];
	const six = samplePrefixes(sentences, 100);
	assert.deepEqual(
		six.map((item) => item.prefix),
		['un ', 'un deux ', 'un deux  trois ', 'a ', 'a b ', 'a b c ']
	);
	assert.equal(six[1].next, '', 'a second space is no next word');
	assert.deepEqual(six[5], { language: 'en', prefix: 'a b c ', previous: 'a b ', next: 'd' });
	assert.deepEqual(six[3], { language: 'en', prefix: 'a ', previous: '', next: 'b ' });
	assert.deepEqual(six[0], { language: 'fr', prefix: 'un ', previous: '', next: 'deux ' });
	// Two of six: the middles of both halves.
	assert.deepEqual(
		samplePrefixes(sentences, 2).map((item) => item.prefix),
		['un deux ', 'a b ']
	);
	assert.deepEqual(
		samplePrefixes(sentences, 4).map((item) => item.prefix),
		['un ', 'un deux  trois ', 'a ', 'a b c ']
	);
	assert.equal(samplePrefixes(sentences, 6).length, 6);
});

const results = (fields) => ({
	aborted: false,
	error: null,
	ttftMs: 1,
	firstCandidateMs: 2,
	allCandidatesMs: 3,
	elapsedMs: 4,
	completionTokens: 5,
	candidates: 6,
	...fields
});

/** A replay context. */
function replayContext(text, options = {}, extra = {}) {
	const progress = [];
	return {
		progress: (message) => progress.push(message),
		messages: progress,
		run: { id: 'run' },
		app: { id: 'app' },
		sentences: [{ language: 'en', text }],
		cancelled: () => false,
		options: {
			keyIntervalMs: 100,
			sentencePauseMs: 700,
			trigger: 'word',
			profile: 'basic',
			api: 'chat',
			replayWords: 4,
			variants: 2,
			replayStrategy: 'n',
			...options
		},
		...extra
	};
}

test('the replay types at its speed, aborting the request in flight', async () => {
	const api = phases(() => results());
	const context = replayContext('ab cd');
	const replay = await api.replayPhase(context);
	const { world } = api;
	assert.equal(replay.cancelled, false);
	assert.deepEqual(world.sleeps, [100, 100, 100, 100, 700]);
	assert.deepEqual(
		world.calls.map((call) => [call.at, call.request.buffer, call.strategy]),
		[
			[700, 'ab ', 'n'],
			[900, 'ab cd', 'n']
		]
	);
	assert.equal(world.calls[0].run, context.run);
	assert.equal(world.calls[0].signal.aborted, true);
	assert.equal(world.calls[1].signal.aborted, false);
	assert.deepEqual(world.built[0].options, {
		profile: 'basic',
		api: 'chat',
		maxWords: 4,
		variants: 2,
		language: 'en'
	});
	assert.equal(world.built[0].app, context.app);
	assert.deepEqual(context.messages, ['replay en 3/5', 'replay en 5/5']);
	const common = {
		language: 'en',
		aborted: false,
		error: null,
		ttftMs: 1,
		firstCandidateMs: 2,
		allCandidatesMs: 3,
		spentMs: 4,
		tokens: 5,
		candidates: 6
	};
	assert.deepEqual(replay.triggers, [
		{ ...common, chars: 3, firedAtMs: 200, windowMs: 200, firstInTime: true, allInTime: true },
		{ ...common, chars: 5, firedAtMs: 400, windowMs: null, firstInTime: true, allInTime: true }
	]);
});

test('every letter fires on request, and a late keystroke is not waited for', async () => {
	const api = phases(() => results());
	const context = replayContext('abc', { trigger: 'letter', keyIntervalMs: 0, sentencePauseMs: 0 });
	const replay = await api.replayPhase(context);
	assert.deepEqual(
		api.world.calls.map((call) => call.request.buffer),
		['a', 'ab', 'abc']
	);
	assert.deepEqual(api.world.sleeps, [0]);
	// Triggers fired at the same instant have no window: nothing supersedes them.
	assert.deepEqual(
		replay.triggers.map((trigger) => trigger.windowMs),
		[null, null, null]
	);
});

test('in time means within the window, both ends included, and needs a time', async () => {
	const times = [
		{ firstCandidateMs: 300, allCandidatesMs: 301 },
		{ firstCandidateMs: 301, allCandidatesMs: 300 },
		{ firstCandidateMs: null, allCandidatesMs: null },
		{ firstCandidateMs: null, allCandidatesMs: null }
	];
	const api = phases((call, index) => results(times[index]));
	const replay = await api.replayPhase(replayContext('ab cd ef gh', { keyIntervalMs: 100 }));
	assert.deepEqual(
		replay.triggers.map((trigger) => trigger.windowMs),
		[300, 300, 200, null]
	);
	assert.deepEqual(
		replay.triggers.map((trigger) => [trigger.firstInTime, trigger.allInTime]),
		[
			[true, false],
			[false, true],
			[false, false],
			[false, false]
		]
	);
});

test('a second space, or a leading one, fires nothing', async () => {
	const api = phases(() => results());
	await api.replayPhase(replayContext(' a  b c', { keyIntervalMs: 0 }));
	assert.deepEqual(
		api.world.calls.map((call) => call.request.buffer),
		[' a ', ' a  b ', ' a  b c']
	);
});

test('each sentence is typed afresh, and a cancel returns what was fired', async () => {
	const api = phases(() => results());
	const context = replayContext(
		'a',
		{},
		{
			sentences: [
				{ language: 'en', text: 'a' },
				{ language: 'fr', text: 'b' }
			]
		}
	);
	const replay = await api.replayPhase(context);
	assert.deepEqual(
		replay.triggers.map((trigger) => [trigger.language, trigger.firedAtMs]),
		[
			['en', 0],
			['fr', 0]
		]
	);
	assert.equal(api.world.calls[0].signal.aborted, false, 'the previous sentence is not aborted');
	let asked = 0;
	const stopped = phases(() => results());
	const cancelled = await stopped.replayPhase(
		replayContext('ab cd', {}, { cancelled: () => ++asked > 3 })
	);
	assert.equal(cancelled.cancelled, true);
	assert.equal(cancelled.triggers.length, 1);
	assert.equal('windowMs' in cancelled.triggers[0], false);
});

/** A sweep or cache context. */
function sweepContext(options = {}, extra = {}) {
	return replayContext(
		'un deux trois ',
		{
			prefixes: 2,
			words: [1, 3],
			strategies: ['single', 'n'],
			repeats: 2,
			metricsUrl: 'http://m',
			variants: 3,
			...options
		},
		extra
	);
}

test('the sweep measures each length and strategy after priming the cache', async () => {
	const api = phases((call, index) => ({ ttftMs: index }));
	const context = sweepContext();
	const sweep = await api.sweepPhase(context);
	const { world } = api;
	assert.equal(sweep.cancelled, false);
	assert.deepEqual(
		sweep.cells.map((cell) => [cell.words, cell.strategy, cell.maxTokens, cell.samples.length]),
		[
			[1, 'single', 10, 4],
			[1, 'n', 10, 4],
			[3, 'single', 30, 4],
			[3, 'n', 30, 4]
		]
	);
	assert.deepEqual(world.scrapes, Array(8).fill('http://m'));
	assert.deepEqual(sweep.cells[1].metricsDelta, { delta: [3, 4] });
	assert.equal(world.events[0], 'scrape');
	assert.equal(world.events[9], 'scrape');
	assert.deepEqual(sweep.cells[0].samples[0], { maxTokens: 10, ttftMs: 1 });
	// The primer: the previous prefix, or the first letter, one variant, one token.
	const [primer, measured, second, last] = world.calls;
	assert.equal(primer.strategy, 'single');
	assert.equal(primer.maxTokens, 1);
	assert.equal(primer.request.buffer, 'u');
	assert.deepEqual(primer.request.options, {
		profile: 'basic',
		api: 'chat',
		maxWords: 1,
		variants: 1,
		language: 'en'
	});
	assert.equal(measured.strategy, 'single');
	assert.equal(measured.request.buffer, 'un ');
	assert.deepEqual(measured.request.options, {
		profile: 'basic',
		api: 'chat',
		maxWords: 1,
		variants: 1,
		language: 'en'
	});
	assert.deepEqual(measured.request.temperatures, [0]);
	assert.equal(second.request.buffer, 'un deux ');
	assert.equal(last.request.buffer, 'un deux trois ');
	assert.deepEqual(world.calls[9].request.options.variants, 3);
	assert.deepEqual(world.calls[9].request.temperatures, [0, 0.1, 0.2]);
	assert.deepEqual(context.messages.slice(0, 5), [
		'sweep 1w single 1',
		'sweep 1w single 2',
		'sweep 1w single 3',
		'sweep 1w single 4',
		'sweep 1w n 1'
	]);
});

test('a single cell keeps one temperature of a request that carries several', async () => {
	const api = phases(() => ({}), [0.4, 0.5]);
	await api.sweepPhase(
		sweepContext({ words: [1], strategies: ['single', 'n'], repeats: 1, prefixes: 1 })
	);
	// Built: the single request and its primer, then the n request and its primer.
	assert.deepEqual(
		api.world.built.map((request) => request.temperatures),
		[[0.4], [0.4, 0.5], [0.4, 0.5], [0.4, 0.5]]
	);
});

test('without a metrics address nothing is scraped, without samples no size', async () => {
	const api = phases(() => ({}));
	const sweep = await api.sweepPhase(sweepContext({ metricsUrl: null, repeats: 0 }));
	assert.deepEqual(api.world.scrapes, []);
	assert.deepEqual(sweep.cells[0], {
		words: 1,
		strategy: 'single',
		maxTokens: null,
		samples: [],
		metricsDelta: null
	});
});

test('a cancelled sweep keeps the finished cells', async () => {
	let asked = 0;
	const api = phases(() => ({}));
	const sweep = await api.sweepPhase(
		sweepContext({ repeats: 1 }, { cancelled: () => ++asked > 3 })
	);
	assert.equal(sweep.cancelled, true);
	assert.deepEqual(
		sweep.cells.map((cell) => cell.strategy),
		['single']
	);
});

test('the cache probes flush, cold, extended and identical prompts', async () => {
	const api = phases((call, index) => ({ ttftMs: index }));
	const context = sweepContext();
	const cache = await api.cachePhase(context);
	const { calls } = api.world;
	assert.deepEqual(cache, {
		cancelled: false,
		rows: [
			{ chars: 3, coldMs: 1, extendedMs: 2, identicalMs: 3 },
			{ chars: 14, coldMs: 5, extendedMs: 6, identicalMs: 7 }
		]
	});
	assert.equal(calls.length, 8);
	assert.equal(
		calls[0].request.buffer,
		'Lorem ipsum dolor sit amet, consectetur adipiscing elit. '.repeat(8)
	);
	assert.deepEqual(calls[0].request.options, {
		profile: 'raw',
		api: 'chat',
		maxWords: 4,
		variants: 1,
		language: 'en'
	});
	assert.deepEqual(
		calls.slice(1, 4).map((call) => call.request.buffer),
		['un ', 'un deux ', 'un deux ']
	);
	assert.equal(calls[1].request.options.profile, 'basic');
	assert.ok(calls.every((call) => call.maxTokens === 1 && call.strategy === 'single'));
	assert.deepEqual(context.messages, ['cache 1', 'cache 2']);
});

test('a cancelled cache phase keeps the finished rows', async () => {
	let asked = 0;
	const api = phases(() => ({ ttftMs: 1 }));
	const cache = await api.cachePhase(sweepContext({}, { cancelled: () => ++asked > 1 }));
	assert.equal(cache.cancelled, true);
	assert.equal(cache.rows.length, 1);
});
