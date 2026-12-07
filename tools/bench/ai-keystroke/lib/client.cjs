// tools/bench/ai-keystroke/lib/client.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — OpenAI-Compatible Streaming Client
 * DESCRIPTION:
 * Sends one streamed completion to any OpenAI-compatible server (MTPLX, Ollama
 * /v1, llama.cpp server, mlx_lm.server, a remote API) and times it: time to the
 * first content token, end of every choice, tokens received, and the server's
 * own counters when it reports them (usage, llama.cpp `timings`, any draft or
 * MTP acceptance field).
 *
 * FEATURES & RATIONALE:
 * 1. Abortable: a superseded keystroke aborts its request; the result still
 *    carries what was spent (elapsed time, tokens received) as waste.
 * 2. Token counts say where they come from: `usage` when the server sends it,
 *    else the number of content deltas. A speculative server may put several
 *    tokens in one delta, so a delta count is labelled an estimate.
 * 3. Unknown speculative-decoding fields are kept verbatim (any key matching
 *    draft/accept/mtp/spec), because no common name exists across servers.
 * ==============================================================================
 */

'use strict';

const { performance } = require('perf_hooks');

const SPEC_KEY = /draft|accept|mtp|spec/i;

/**
 * Copies every speculative-decoding field of an object, one level deep.
 * @param {object|undefined} source A usage or timings object.
 * @param {object} into Destination.
 */
function collectSpecFields(source, into) {
	if (!source || typeof source !== 'object') return;
	for (const [key, value] of Object.entries(source)) {
		if (SPEC_KEY.test(key) && (typeof value === 'number' || typeof value === 'string'))
			into[key] = value;
		else if (value && typeof value === 'object' && !Array.isArray(value))
			for (const [inner, innerValue] of Object.entries(value))
				if (SPEC_KEY.test(inner) && typeof innerValue === 'number')
					into[`${key}.${inner}`] = innerValue;
	}
}

/**
 * Streams one request.
 * @param {object} endpoint { baseUrl, apiKey, timeoutMs }.
 * @param {string} route "chat/completions" or "completions".
 * @param {object} body The JSON body; stream is forced on.
 * @param {AbortSignal} [signal] Abort signal of a superseded keystroke.
 * @returns {Promise<object>} Timing record (never throws on abort).
 */
async function streamRequest(endpoint, route, body, signal) {
	const started = performance.now();
	const record = {
		ok: false,
		aborted: false,
		error: null,
		ttftMs: null,
		totalMs: null,
		choiceEndMs: {},
		texts: {},
		deltas: 0,
		reasoningDeltas: 0,
		completionTokens: null,
		promptTokens: null,
		tokenSource: 'deltas',
		spec: {},
		timings: null,
		logprobs: null
	};
	const controller = new AbortController();
	const onAbort = () => controller.abort();
	if (signal) {
		if (signal.aborted) controller.abort();
		else signal.addEventListener('abort', onAbort, { once: true });
	}
	const timer = setTimeout(() => controller.abort(), endpoint.timeoutMs);
	try {
		const headers = { 'Content-Type': 'application/json' };
		if (endpoint.apiKey) headers.Authorization = `Bearer ${endpoint.apiKey}`;
		const response = await fetch(`${endpoint.baseUrl.replace(/\/$/, '')}/${route}`, {
			method: 'POST',
			headers,
			body: JSON.stringify({
				...body,
				stream: true,
				stream_options: { include_usage: true }
			}),
			signal: controller.signal
		});
		if (!response.ok) {
			record.error = `HTTP ${response.status}: ${(await response.text()).slice(0, 200)}`;
			return record;
		}
		const decoder = new TextDecoder();
		let pending = '';
		for await (const chunk of response.body) {
			pending += decoder.decode(chunk, { stream: true });
			let newline;
			while ((newline = pending.indexOf('\n')) >= 0) {
				const line = pending.slice(0, newline).trim();
				pending = pending.slice(newline + 1);
				if (!line.startsWith('data:')) continue;
				const data = line.slice(5).trim();
				if (data === '[DONE]') continue;
				let event;
				try {
					event = JSON.parse(data);
				} catch {
					continue;
				}
				const now = performance.now() - started;
				for (const choice of event.choices || []) {
					const index = choice.index || 0;
					const text = choice.delta?.content ?? choice.text ?? '';
					if (text) {
						if (record.ttftMs === null) record.ttftMs = now;
						record.texts[index] = (record.texts[index] || '') + text;
						record.deltas += 1;
					}
					// A thinking model that ignored the switch spends its budget here
					if (choice.delta?.reasoning_content || choice.delta?.reasoning)
						record.reasoningDeltas += 1;
					if (choice.logprobs && record.logprobs === null) record.logprobs = choice.logprobs;
					if (choice.finish_reason) record.choiceEndMs[index] = now;
				}
				if (event.usage) {
					if (typeof event.usage.completion_tokens === 'number') {
						record.completionTokens = event.usage.completion_tokens;
						record.tokenSource = 'usage';
					}
					if (typeof event.usage.prompt_tokens === 'number')
						record.promptTokens = event.usage.prompt_tokens;
					collectSpecFields(event.usage, record.spec);
				}
				if (event.timings) {
					record.timings = event.timings;
					collectSpecFields(event.timings, record.spec);
				}
				collectSpecFields(event, record.spec);
			}
		}
		record.ok = true;
	} catch (error) {
		if (controller.signal.aborted && signal?.aborted) record.aborted = true;
		else record.error = controller.signal.aborted ? 'timeout' : String(error.message || error);
	} finally {
		clearTimeout(timer);
		if (signal) signal.removeEventListener('abort', onAbort);
		record.totalMs = performance.now() - started;
		if (record.completionTokens === null) record.completionTokens = record.deltas;
	}
	return record;
}

/**
 * Reads a metrics endpoint (Prometheus text or JSON) into flat numeric pairs.
 * @param {string} url Metrics URL.
 * @returns {Promise<Object<string, number>>}
 */
async function scrapeMetrics(url) {
	const response = await fetch(url);
	if (!response.ok) throw new Error(`metrics ${url}: HTTP ${response.status}`);
	const text = await response.text();
	const values = {};
	try {
		const flatten = (value, prefix) => {
			if (typeof value === 'number') values[prefix] = value;
			else if (value && typeof value === 'object')
				for (const [key, inner] of Object.entries(value))
					flatten(inner, prefix ? `${prefix}.${key}` : key);
		};
		flatten(JSON.parse(text), '');
		return values;
	} catch {
		for (const line of text.split('\n')) {
			if (!line || line.startsWith('#')) continue;
			const match = /^(\S+)\s+(-?[\d.eE+-]+)/.exec(line);
			if (match) values[match[1]] = Number(match[2]);
		}
		return values;
	}
}

/**
 * The speculative-decoding counters that changed between two scrapes.
 * @param {Object<string, number>} before Earlier scrape.
 * @param {Object<string, number>} after Later scrape.
 * @returns {Object<string, number>}
 */
function specDelta(before, after) {
	const delta = {};
	for (const [key, value] of Object.entries(after))
		if (SPEC_KEY.test(key) && typeof before[key] === 'number' && value !== before[key])
			delta[key] = value - before[key];
	return delta;
}

module.exports = { streamRequest, scrapeMetrics, specDelta, collectSpecFields };
