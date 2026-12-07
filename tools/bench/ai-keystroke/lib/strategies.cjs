// tools/bench/ai-keystroke/lib/strategies.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Variant Strategies
 * DESCRIPTION:
 * Produces the K candidate continuations of one trigger in one of five ways,
 * so their cost can be compared against a single candidate:
 *   single      one request, one candidate (the baseline);
 *   sequential  K requests one after another, each at its variant temperature
 *               (what every driver does today, request_plan/batching.lua);
 *   parallel    K concurrent requests (needs server slots: llama.cpp
 *               --parallel, OLLAMA_NUM_PARALLEL; one slot serialises them);
 *   n           one request with n=K (one prefill, batched decode) — the
 *               result says when the server ignored n;
 *   branch      one 1-token request with top_logprobs=K, then K concurrent
 *               continuations, each forced to start with a different first
 *               token (completions: prompt + token; chat: a trailing assistant
 *               message, which only some servers continue).
 *
 * FEATURES & RATIONALE:
 * 1. Every time is measured from the trigger, so "first candidate" and "all
 *    candidates" compare across strategies whatever their request count.
 * 2. A strategy the server cannot honour is reported unsupported, with the
 *    reason, instead of a misleading time.
 * ==============================================================================
 */

'use strict';

const { performance } = require('perf_hooks');
const { streamRequest } = require('./client.cjs');

const STRATEGIES = ['single', 'sequential', 'parallel', 'n', 'branch'];

/**
 * Builds the JSON body of one request.
 * @param {object} run { api, model, extraBody, stop }.
 * @param {object} request buildRequest() result.
 * @param {object} overrides Fields to set last.
 * @returns {object}
 */
function bodyFor(run, request, overrides) {
	const base = {
		model: run.model,
		max_tokens: request.maxTokens,
		temperature: request.temperatures[0],
		...(run.stop ? { stop: request.stop } : {})
	};
	if (run.api === 'completions') base.prompt = request.prompt;
	else base.messages = request.messages;
	return { ...base, ...run.extraBody, ...overrides };
}

/**
 * Sends one timed request whose times are re-based on the trigger.
 * @returns {Promise<object>}
 */
async function timed(run, body, signal, origin) {
	const offset = performance.now() - origin;
	const route = run.api === 'completions' ? 'completions' : 'chat/completions';
	const record = await streamRequest(run.endpoint, route, body, signal);
	record.startMs = offset;
	if (record.ttftMs !== null) record.ttftMs += offset;
	record.endMs = offset + record.totalMs;
	for (const key of Object.keys(record.choiceEndMs)) record.choiceEndMs[key] += offset;
	return record;
}

/**
 * The first token of each of the K most likely first tokens.
 * @param {object|null} logprobs The first content chunk's logprobs.
 * @returns {string[]}
 */
function topFirstTokens(logprobs) {
	const first = logprobs?.content?.[0];
	if (first?.top_logprobs) return first.top_logprobs.map((entry) => entry.token);
	const legacy = logprobs?.top_logprobs?.[0];
	if (legacy && typeof legacy === 'object') return Object.keys(legacy);
	return [];
}

/**
 * Produces K candidates for one trigger.
 * @param {object} run { endpoint, api, model, extraBody, stop }.
 * @param {object} request buildRequest() result (temperatures has K entries).
 * @param {string} strategy One of STRATEGIES.
 * @param {AbortSignal} [signal] Aborted when the trigger is superseded.
 * @returns {Promise<object>} Summary with records.
 */
async function runStrategy(run, request, strategy, signal) {
	const k = request.temperatures.length;
	const origin = performance.now();
	const records = [];
	let candidates = 0;
	let unsupported = null;
	if (strategy === 'single') {
		records.push(await timed(run, bodyFor(run, request, {}), signal, origin));
		candidates = records[0].ok ? 1 : 0;
	} else if (strategy === 'sequential') {
		for (let index = 0; index < k && !signal?.aborted; index += 1) {
			const record = await timed(
				run,
				bodyFor(run, request, { temperature: request.temperatures[index] }),
				signal,
				origin
			);
			records.push(record);
			if (!record.ok) break;
			candidates += 1;
		}
	} else if (strategy === 'parallel') {
		const all = await Promise.all(
			request.temperatures.map((temperature) =>
				timed(run, bodyFor(run, request, { temperature }), signal, origin)
			)
		);
		records.push(...all);
		candidates = all.filter((record) => record.ok).length;
	} else if (strategy === 'n') {
		const record = await timed(
			run,
			bodyFor(run, request, { n: k, temperature: request.temperatures[k - 1] }),
			signal,
			origin
		);
		records.push(record);
		candidates = record.ok ? Object.keys(record.texts).length : 0;
		if (record.ok && candidates < k)
			unsupported = `server returned ${candidates} choice(s) for n=${k}`;
	} else if (strategy === 'branch') {
		const logprobFields =
			run.api === 'completions' ? { logprobs: k } : { logprobs: true, top_logprobs: k };
		const probe = await timed(
			run,
			bodyFor(run, request, { max_tokens: 1, temperature: 0, ...logprobFields }),
			signal,
			origin
		);
		records.push(probe);
		const tokens = topFirstTokens(probe.logprobs).slice(0, k);
		if (probe.ok && tokens.length < k)
			unsupported = `server returned ${tokens.length} top logprob(s) for ${k}`;
		else if (probe.ok) {
			const branches = await Promise.all(
				tokens.map((token) => {
					const overrides = { max_tokens: Math.max(1, request.maxTokens - 1) };
					if (run.api === 'completions') overrides.prompt = request.prompt + token;
					else overrides.messages = [...request.messages, { role: 'assistant', content: token }];
					return timed(run, bodyFor(run, request, overrides), signal, origin);
				})
			);
			records.push(...branches);
			candidates = branches.filter((record) => record.ok).length;
		}
	} else throw new Error(`Unknown strategy: ${strategy}`);

	const contentRecords = strategy === 'branch' ? records.slice(1) : records;
	const firstTokens = records.map((record) => record.ttftMs).filter((value) => value !== null);
	const candidateEnds = [];
	for (const record of contentRecords) {
		if (!record.ok) continue;
		const ends = Object.values(record.choiceEndMs);
		if (ends.length) candidateEnds.push(...ends);
		else candidateEnds.push(record.endMs);
	}
	candidateEnds.sort((a, b) => a - b);
	const spec = {};
	for (const record of records)
		for (const [key, value] of Object.entries(record.spec))
			if (typeof value === 'number') spec[key] = (spec[key] || 0) + value;
	// Decode rate of each streamed request after its first token, in tokens/s
	const decodeRates = contentRecords
		.filter((record) => record.ok && record.ttftMs !== null && record.completionTokens > 1)
		.map(
			(record) =>
				((record.completionTokens - 1) * 1000) / Math.max(1e-3, record.endMs - record.ttftMs)
		);
	return {
		strategy,
		decodeRates,
		reasoningDeltas: records.reduce((sum, record) => sum + record.reasoningDeltas, 0),
		requested: strategy === 'single' ? 1 : k,
		candidates,
		unsupported,
		aborted: records.some((record) => record.aborted) || Boolean(signal?.aborted),
		error: records.find((record) => record.error)?.error || null,
		requests: records.length,
		ttftMs: firstTokens.length ? Math.min(...firstTokens) : null,
		firstCandidateMs: candidateEnds[0] ?? null,
		allCandidatesMs:
			candidateEnds.length >= (strategy === 'single' ? 1 : k) ? candidateEnds.at(-1) : null,
		elapsedMs: performance.now() - origin,
		completionTokens: records.reduce((sum, record) => sum + (record.completionTokens || 0), 0),
		promptTokens: records.reduce((sum, record) => sum + (record.promptTokens || 0), 0),
		tokenSource: records.every((record) => record.tokenSource === 'usage') ? 'usage' : 'deltas',
		spec,
		texts: contentRecords.flatMap((record) => Object.values(record.texts))
	};
}

module.exports = { STRATEGIES, runStrategy, bodyFor, topFirstTokens };
