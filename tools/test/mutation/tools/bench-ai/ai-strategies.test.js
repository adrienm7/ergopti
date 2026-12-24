// tools/test/mutation/tools/bench-ai/ai-strategies.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Variant Strategy Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/lib/strategies.cjs with a fake streamed request and
 * clock: the bodies each strategy sends, the times re-based on the trigger and
 * the summary of its records.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load } = loader;
const SCRIPT = 'bench/ai-keystroke/lib/strategies.cjs';

/** A record as the client returns it. */
const record = (fields = {}) => ({
	ok: true,
	aborted: false,
	error: null,
	ttftMs: 5,
	totalMs: 40,
	choiceEndMs: { 0: 30 },
	texts: { 0: 't' },
	completionTokens: 4,
	promptTokens: 2,
	reasoningDeltas: 0,
	tokenSource: 'usage',
	spec: {},
	logprobs: null,
	...fields
});

/**
 * The strategies over a fake client. Each call of the clock returns the next
 * value of `ticks`, the last one repeating.
 * @param {(index: number, body: object) => object} answer The record of each request.
 * @param {number[]} [ticks]
 */
function strategies(answer, ticks = [1000]) {
	const calls = [];
	let tick = 0;
	const api = load(SCRIPT, {
		stubs: {
			perf_hooks: { performance: { now: () => ticks[Math.min(tick++, ticks.length - 1)] } },
			'./client.cjs': {
				streamRequest: async (endpoint, route, body, signal) => {
					calls.push({ endpoint, route, body, signal });
					return answer(calls.length - 1, body);
				}
			}
		}
	}).exports;
	return { ...api, calls };
}

const run = {
	endpoint: { id: 1 },
	api: 'chat',
	model: 'm',
	extraBody: { extra: true },
	stop: true
};
const request = {
	maxTokens: 20,
	temperatures: [0.1, 0.2, 0.3],
	stop: ['\n'],
	messages: [{ role: 'user', content: 'u' }],
	prompt: 'p'
};
const base = {
	model: 'm',
	max_tokens: 20,
	temperature: 0.1,
	stop: ['\n'],
	messages: request.messages,
	extra: true
};

test('the body follows the API and the switches, overrides last', () => {
	const { bodyFor, STRATEGIES } = strategies();
	assert.deepEqual(STRATEGIES, ['single', 'sequential', 'parallel', 'n', 'branch']);
	assert.deepEqual(bodyFor(run, request, {}), base);
	assert.deepEqual(
		bodyFor({ model: 'm', api: 'completions', stop: false, extraBody: { model: 'x' } }, request, {
			max_tokens: 1
		}),
		{
			model: 'x',
			max_tokens: 1,
			temperature: 0.1,
			prompt: 'p'
		}
	);
});

test('the first tokens come from either logprobs shape', () => {
	const { topFirstTokens } = strategies();
	assert.deepEqual(
		topFirstTokens({ content: [{ top_logprobs: [{ token: 'a' }, { token: 'b' }] }] }),
		['a', 'b']
	);
	assert.deepEqual(topFirstTokens({ top_logprobs: [{ x: -1, y: -2 }] }), ['x', 'y']);
	assert.deepEqual(topFirstTokens({ content: [{}], top_logprobs: [{ z: 0 }] }), ['z']);
	for (const logprobs of [
		null,
		undefined,
		{},
		{ content: [] },
		{ top_logprobs: [] },
		{ top_logprobs: [null] },
		{ top_logprobs: ['ab'] }
	])
		assert.deepEqual(topFirstTokens(logprobs), [], JSON.stringify(logprobs));
});

test('single sends one request, its times counted from the trigger', async () => {
	// origin 1000, request sent at 1007, summary at 1100.
	const api = strategies(() => record({ spec: { draft: 2, note: 'x' } }), [1000, 1007, 1100]);
	const signal = new AbortController().signal;
	const result = await api.runStrategy(run, request, 'single', signal);
	assert.deepEqual(api.calls, [
		{ endpoint: run.endpoint, route: 'chat/completions', body: base, signal }
	]);
	assert.deepEqual(result, {
		strategy: 'single',
		decodeRates: [(3 * 1000) / (47 - 12)],
		reasoningDeltas: 0,
		requested: 1,
		candidates: 1,
		unsupported: null,
		aborted: false,
		error: null,
		requests: 1,
		ttftMs: 12,
		firstCandidateMs: 37,
		allCandidatesMs: 37,
		elapsedMs: 100,
		completionTokens: 4,
		promptTokens: 2,
		tokenSource: 'usage',
		spec: { draft: 2 },
		texts: ['t']
	});
});

test('a failed single request has no candidate and keeps its error', async () => {
	const api = strategies(() =>
		record({
			ok: false,
			error: 'bad',
			ttftMs: null,
			completionTokens: null,
			promptTokens: null,
			tokenSource: 'deltas',
			texts: {}
		})
	);
	const result = await api.runStrategy({ ...run, api: 'completions' }, request, 'single');
	assert.equal(api.calls[0].route, 'completions');
	assert.equal(result.candidates, 0);
	assert.equal(result.error, 'bad');
	assert.equal(result.ttftMs, null);
	assert.equal(result.firstCandidateMs, null);
	assert.equal(result.allCandidatesMs, null);
	assert.equal(result.completionTokens, 0);
	assert.equal(result.promptTokens, 0);
	assert.equal(result.tokenSource, 'deltas');
	assert.deepEqual(result.decodeRates, []);
});

test('sequential sends one temperature after another and stops at a failure', async () => {
	const all = strategies(
		(index) =>
			record({
				totalMs: [50, 10, 30][index],
				choiceEndMs: {},
				spec: { accept: 1 },
				reasoningDeltas: index,
				ttftMs: [9, 3, 6][index]
			}),
		[0, 0, 100, 200, 300]
	);
	const result = await all.runStrategy(run, request, 'sequential');
	assert.deepEqual(
		all.calls.map((call) => call.body.temperature),
		[0.1, 0.2, 0.3]
	);
	assert.equal(result.requested, 3);
	assert.equal(result.candidates, 3);
	// Ends without finish reasons: 0+50, 100+10, 200+30, sorted by value.
	assert.equal(result.firstCandidateMs, 50);
	assert.equal(result.allCandidatesMs, 230);
	assert.equal(result.ttftMs, 9);
	assert.deepEqual(result.spec, { accept: 3 });
	assert.equal(result.reasoningDeltas, 3);
	assert.equal(result.completionTokens, 12);
	assert.equal(result.promptTokens, 6);
	const broken = strategies((index) => record({ ok: index === 0 }));
	const partial = await broken.runStrategy(run, request, 'sequential');
	assert.equal(broken.calls.length, 2);
	assert.equal(partial.candidates, 1);
	assert.equal(partial.requests, 2);
	assert.equal(partial.allCandidatesMs, null);
	assert.equal(partial.firstCandidateMs, 30);
});

test('an aborted trigger sends nothing more and is reported aborted', async () => {
	const controller = new AbortController();
	const api = strategies(() => (controller.abort(), record()));
	const result = await api.runStrategy(run, request, 'sequential', controller.signal);
	assert.equal(api.calls.length, 1);
	assert.equal(result.aborted, true);
	const one = strategies((index) => record({ aborted: index === 1 }));
	assert.equal((await one.runStrategy(run, request, 'parallel')).aborted, true);
});

test('parallel sends every temperature and counts those that succeeded', async () => {
	const api = strategies((index) =>
		record({
			ok: index !== 1,
			choiceEndMs: { 0: [30, 1, 10][index] },
			texts: { 0: `${index}` },
			tokenSource: index ? 'usage' : 'deltas'
		})
	);
	const result = await api.runStrategy(run, request, 'parallel');
	assert.deepEqual(
		api.calls.map((call) => call.body.temperature),
		[0.1, 0.2, 0.3]
	);
	assert.equal(result.candidates, 2);
	assert.equal(result.requests, 3);
	assert.equal(result.firstCandidateMs, 10);
	assert.equal(result.allCandidatesMs, null);
	assert.equal(result.tokenSource, 'deltas');
	assert.deepEqual(result.texts, ['0', '1', '2']);
});

test('n asks for every choice in one request and says when fewer came', async () => {
	const full = strategies(() =>
		record({ choiceEndMs: { 0: 8, 1: 20, 2: 9 }, texts: { 0: 'a', 1: 'b', 2: 'c' } })
	);
	const result = await full.runStrategy(run, request, 'n');
	assert.deepEqual(full.calls[0].body, { ...base, n: 3, temperature: 0.3 });
	assert.equal(result.candidates, 3);
	assert.equal(result.unsupported, null);
	assert.equal(result.firstCandidateMs, 8);
	assert.equal(result.allCandidatesMs, 20);
	assert.deepEqual(result.texts, ['a', 'b', 'c']);
	const short = await strategies(() => record()).runStrategy(run, request, 'n');
	assert.equal(short.unsupported, 'server returned 1 choice(s) for n=3');
	const failed = await strategies(() => record({ ok: false })).runStrategy(run, request, 'n');
	assert.equal(failed.unsupported, null);
	assert.equal(failed.candidates, 0);
});

const top = (...tokens) => ({ content: [{ top_logprobs: tokens.map((token) => ({ token })) }] });

test('branch probes one token then continues each of the top K', async () => {
	const api = strategies((index) =>
		record(
			index === 0
				? { logprobs: top('a', 'b', 'c', 'd'), choiceEndMs: { 0: 1 }, completionTokens: 50 }
				: { choiceEndMs: { 0: 10 * index }, ok: index !== 3 }
		)
	);
	const result = await api.runStrategy(run, request, 'branch');
	assert.deepEqual(api.calls[0].body, {
		...base,
		max_tokens: 1,
		temperature: 0,
		logprobs: true,
		top_logprobs: 3
	});
	assert.deepEqual(
		api.calls.slice(1).map((call) => call.body),
		['a', 'b', 'c'].map((token) => ({
			...base,
			max_tokens: 19,
			messages: [...request.messages, { role: 'assistant', content: token }]
		}))
	);
	assert.equal(result.candidates, 2);
	assert.equal(result.requests, 4);
	// The probe is neither a candidate nor a decode rate.
	assert.equal(result.firstCandidateMs, 10);
	assert.equal(result.decodeRates.length, 2);
	assert.equal(result.texts.length, 3);
});

test('a completion branch continues the prompt and asks for K logprobs', async () => {
	const api = strategies((index) => record(index === 0 ? { logprobs: top('x', 'y', 'z') } : {}));
	const result = await api.runStrategy(
		{ ...run, api: 'completions' },
		{ ...request, maxTokens: 1 },
		'branch'
	);
	assert.equal(api.calls[0].body.logprobs, 3);
	assert.equal('top_logprobs' in api.calls[0].body, false);
	assert.deepEqual(
		api.calls.slice(1).map((call) => [call.body.prompt, call.body.max_tokens]),
		[
			['px', 1],
			['py', 1],
			['pz', 1]
		]
	);
	assert.equal(result.candidates, 3);
	assert.equal(result.unsupported, null);
});

test('a branch without enough logprobs is unsupported, a failed probe just fails', async () => {
	const few = strategies(() => record({ logprobs: top('a') }));
	const result = await few.runStrategy(run, request, 'branch');
	assert.equal(result.unsupported, 'server returned 1 top logprob(s) for 3');
	assert.equal(few.calls.length, 1);
	assert.equal(result.candidates, 0);
	for (const logprobs of [null, top('a', 'b', 'c')]) {
		const failed = strategies(() => record({ ok: false, logprobs }));
		const report = await failed.runStrategy(run, request, 'branch');
		assert.equal(report.unsupported, null);
		assert.equal(failed.calls.length, 1);
		assert.equal(report.candidates, 0);
	}
});

test('a decode rate needs a success, a first token and more than one token', async () => {
	const api = strategies((index) =>
		record([{ completionTokens: 2 }, { completionTokens: 1 }, { ttftMs: null }][index])
	);
	const result = await api.runStrategy(run, request, 'parallel');
	assert.deepEqual(result.decodeRates, [1000 / 35]);
	assert.equal(result.ttftMs, 5);
	const instant = strategies(() => record({ ttftMs: 40 }));
	assert.deepEqual((await instant.runStrategy(run, request, 'single')).decodeRates, [3000 / 1e-3]);
});

test('an unknown strategy is refused', async () => {
	const api = strategies(() => record());
	await assert.rejects(api.runStrategy(run, request, 'beam'), {
		message: 'Unknown strategy: beam'
	});
	assert.equal(api.calls.length, 0);
});
