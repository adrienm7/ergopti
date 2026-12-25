// tools/bench/ai-keystroke/lib/mock-server.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark — Deterministic Mock Server
 * DESCRIPTION:
 * A small OpenAI-compatible server with a cost model, so CI can run the whole
 * benchmark without a model: prefill costs time per prompt token not already in
 * the slot's cache, decode costs time per forward pass, and a forward pass may
 * emit several tokens (simulated multi-token prediction) at a fixed acceptance.
 *
 * FEATURES & RATIONALE:
 * 1. One slot by default, serving one request at a time like Ollama with
 *    OLLAMA_NUM_PARALLEL=1, so a stale request that is not aborted delays the
 *    next one and the benchmark can see it.
 * 2. A client disconnect stops generation, as llama.cpp and Ollama do; with
 *    abortOnDisconnect false it keeps decoding, as mlx_lm.server does, and
 *    stats.wastedTokens counts what was decoded for nobody.
 * 3. Supports n, logprobs/top_logprobs and a trailing assistant message, the
 *    three features the variant strategies depend on; each can be switched off
 *    to test the benchmark's "unsupported" detection.
 * 4. Exposes /metrics with draft/accepted counters, the shape the benchmark
 *    diffs for speculative servers.
 * 5. Serves Ollama's /api/chat (NDJSON stream, options.num_predict, no n)
 *    besides the OpenAI routes, so the drivers' exact request and their
 *    cancellation (killing the curl that holds the stream) can be replayed.
 * ==============================================================================
 */

'use strict';

const http = require('http');

const WORDS = 'que tout est prêt pour la réunion de demain matin avec toute l’équipe'.split(' ');
const CHARS_PER_TOKEN = 4;
// Bounds of one request: far above what the benchmark sends (a few
// candidates, a few dozen tokens), and low enough that a malformed body is
// refused instead of sizing an array or a decode loop from it.
const MAX_BODY_BYTES = 1024 * 1024;
const MAX_CHOICES = 64;
const MAX_COMPLETION_TOKENS = 4096;
const MAX_TOP_LOGPROBS = 20;

/**
 * Reads an optional count of a request body within its bounds.
 * @param {*} value The field, undefined when the request leaves it out.
 * @param {number} fallback The count when the field is left out.
 * @param {number} max The largest count served.
 * @param {string} name Field name, for the error.
 * @returns {number} The count.
 * @throws {RangeError} When the field is not an integer from 1 to max.
 */
function boundedCount(value, fallback, max, name) {
	if (value === undefined || value === null) return fallback;
	if (!Number.isInteger(value) || value < 1 || value > max)
		throw new RangeError(
			`${name} must be an integer from 1 to ${max}, got ${JSON.stringify(value)}`
		);
	return value;
}

/**
 * The counts one request asks for, each checked against its bound.
 * @param {object} body Parsed request body.
 * @param {boolean} ollama Whether the request came through /api/chat.
 * @param {boolean} supportsN Whether the mock serves n.
 * @returns {{n: number, maxTokens: number, topLogprobs: number}}
 * @throws {RangeError} When a count is out of bounds.
 */
function requestBudget(body, ollama, supportsN) {
	if (!body || typeof body !== 'object') throw new RangeError('the body must be a JSON object');
	const n = boundedCount(body.n, 1, MAX_CHOICES, 'n');
	const maxTokens = boundedCount(
		ollama ? body.options && body.options.num_predict : body.max_tokens,
		16,
		MAX_COMPLETION_TOKENS,
		ollama ? 'options.num_predict' : 'max_tokens'
	);
	const logprobs = typeof body.logprobs === 'number' ? body.logprobs : undefined;
	const topLogprobs = boundedCount(
		body.top_logprobs ?? logprobs,
		1,
		MAX_TOP_LOGPROBS,
		'top_logprobs'
	);
	// Ollama has no n (measured on 0.33.3) and reads its budget from options.num_predict
	return { n: supportsN && !ollama ? n : 1, maxTokens, topLogprobs };
}

/**
 * Starts the mock.
 * @param {object} options { prefillMsPerToken, decodeMsPerStep, mtpDepth,
 *   mtpAcceptance, slots, supportsN, supportsLogprobs, abortOnDisconnect, port }.
 * @returns {Promise<{url: string, close: Function, stats: object, bodies: object[]}>}
 */
async function startMock(options = {}) {
	const config = {
		prefillMsPerToken: 0.2,
		decodeMsPerStep: 4,
		mtpDepth: 1,
		mtpAcceptance: 1,
		slots: 1,
		supportsN: true,
		supportsLogprobs: true,
		// Ollama and llama.cpp stop a sequence whose client disconnected; a server
		// that does not (mlx_lm.server) keeps decoding it to the end.
		abortOnDisconnect: true,
		...options
	};
	const stats = {
		requests: 0,
		aborted: 0,
		drafted: 0,
		accepted: 0,
		prefillTokens: 0,
		decodedTokens: 0,
		// Tokens decoded for a client that had already gone away
		wastedTokens: 0,
		// Requests whose decoding is under way, to see a cancel stop them all
		active: 0
	};
	const bodies = [];
	const slotCache = [];
	// The request that last used each slot; an unused slot has none.
	const slotUsed = new Array(config.slots).fill(0);
	let uses = 0;
	let busy = 0;
	const queue = [];
	const acquire = () =>
		new Promise((resolve) => {
			if (busy < config.slots) {
				busy += 1;
				resolve();
			} else queue.push(resolve);
		});
	const release = () => {
		const next = queue.shift();
		if (next) next();
		else busy -= 1;
	};
	const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

	const generate = async (request, response, body, route, budget) => {
		const promptText =
			route === 'completions'
				? String(body.prompt)
				: body.messages.map((message) => message.content).join('\n');
		const ollama = route === 'api/chat';
		await acquire();
		let closed = false;
		response.on('close', () => {
			if (!response.writableEnded) {
				closed = true;
				stats.aborted += 1;
			}
		});
		try {
			let best = 0;
			// A prompt no slot shares anything with takes the least recently used one.
			let bestSlot = slotUsed.indexOf(Math.min(...slotUsed));
			for (let slot = 0; slot < config.slots; slot += 1) {
				const cached = slotCache[slot] || '';
				let common = 0;
				while (common < cached.length && cached[common] === promptText[common]) common += 1;
				if (common > best) {
					best = common;
					bestSlot = slot;
				}
			}
			slotCache[bestSlot] = promptText;
			slotUsed[bestSlot] = ++uses;
			const newTokens = Math.ceil((promptText.length - best) / CHARS_PER_TOKEN);
			stats.prefillTokens += newTokens;
			await sleep(newTokens * config.prefillMsPerToken);
			const { n, maxTokens } = budget;
			const streaming = !ollama || body.stream !== false;
			response.writeHead(200, {
				'Content-Type': ollama ? 'application/x-ndjson' : 'text/event-stream'
			});
			const id = `mock-${stats.requests}`;
			let whole = '';
			const send = (payload) => {
				if (!ollama) {
					response.write(`data: ${JSON.stringify({ id, ...payload })}\n\n`);
					return;
				}
				const content = payload.choices.map((choice) => choice.delta.content).join('');
				if (!streaming) whole += content;
				else
					response.write(
						`${JSON.stringify({ model: body.model, message: { role: 'assistant', content }, done: false })}\n`
					);
			};
			const produced = new Array(n).fill(0);
			const keepDecoding = () => !closed || !config.abortOnDisconnect;
			stats.active += 1;
			while (keepDecoding() && produced.some((count) => count < maxTokens)) {
				await sleep(config.decodeMsPerStep);
				// One verified token per pass plus the accepted share of the drafted ones
				const accepted = 1 + Math.round((config.mtpDepth - 1) * config.mtpAcceptance);
				stats.drafted += config.mtpDepth - 1;
				stats.accepted += accepted - 1;
				for (let index = 0; index < n; index += 1) {
					if (produced[index] >= maxTokens) continue;
					const take = Math.min(accepted, maxTokens - produced[index]);
					let text = '';
					for (let token = 0; token < take; token += 1)
						text += ` ${WORDS[(produced[index] + token + index) % WORDS.length]}`;
					produced[index] += take;
					stats.decodedTokens += take;
					if (closed) stats.wastedTokens += take;
					const choice =
						route === 'completions' ? { index, text } : { index, delta: { content: text } };
					if (produced[index] === 1 && config.supportsLogprobs && body.logprobs) {
						const top = budget.topLogprobs;
						choice.logprobs = {
							content: [
								{
									token: text,
									top_logprobs: WORDS.slice(0, top).map((word, rank) => ({
										token: ` ${word}`,
										logprob: -rank
									}))
								}
							]
						};
					}
					if (produced[index] >= maxTokens) choice.finish_reason = 'length';
					if (!closed) send({ choices: [choice] });
				}
			}
			stats.active -= 1;
			const promptTokens = Math.ceil(promptText.length / CHARS_PER_TOKEN);
			const completionTokens = produced.reduce((sum, count) => sum + count, 0);
			if (!closed && ollama) {
				const done = { model: body.model, done: true, done_reason: 'length' };
				done.prompt_eval_count = promptTokens;
				done.eval_count = completionTokens;
				if (!streaming) done.message = { role: 'assistant', content: whole };
				response.end(`${JSON.stringify(done)}\n`);
			} else if (!closed) {
				send({
					choices: [],
					usage: { prompt_tokens: promptTokens, completion_tokens: completionTokens }
				});
				response.end('data: [DONE]\n\n');
			}
		} finally {
			release();
		}
	};

	const server = http.createServer((request, response) => {
		if (request.method === 'GET' && request.url === '/metrics') {
			response.writeHead(200, { 'Content-Type': 'text/plain' });
			response.end(
				`mock_requests_total ${stats.requests}\nmock_mtp_draft_tokens_total ${stats.drafted}\n` +
					`mock_mtp_accepted_tokens_total ${stats.accepted}\n`
			);
			return;
		}
		if (request.method === 'GET' && request.url === '/v1/models') {
			response.writeHead(200, { 'Content-Type': 'application/json' });
			response.end(JSON.stringify({ data: [{ id: 'mock' }] }));
			return;
		}
		const route =
			request.url === '/v1/completions'
				? 'completions'
				: request.url === '/api/chat'
					? 'api/chat'
					: 'chat/completions';
		let raw = '';
		let refused = false;
		const refuse = (status, message) => {
			refused = true;
			response.writeHead(status, { 'Content-Type': 'text/plain' });
			response.end(message);
		};
		request.on('data', (chunk) => {
			if (refused) return;
			raw += chunk;
			if (Buffer.byteLength(raw) > MAX_BODY_BYTES)
				refuse(413, `a body over ${MAX_BODY_BYTES} bytes`);
		});
		request.on('end', () => {
			if (refused) return;
			let body;
			let budget;
			try {
				body = JSON.parse(raw);
				budget = requestBudget(body, route === 'api/chat', config.supportsN);
			} catch (error) {
				refuse(400, String(error.message));
				return;
			}
			stats.requests += 1;
			bodies.push(body);
			generate(request, response, body, route, budget).catch((error) => {
				if (!response.headersSent) response.writeHead(500);
				response.end(String(error));
			});
		});
	});
	await new Promise((resolve) => server.listen(config.port || 0, '127.0.0.1', resolve));
	return {
		url: `http://127.0.0.1:${server.address().port}`,
		stats,
		bodies,
		close: () =>
			new Promise((resolve) => {
				server.closeAllConnections();
				server.close(resolve);
			})
	};
}

module.exports = { startMock };
