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
 * 2. A client disconnect stops generation, as llama.cpp and Ollama do.
 * 3. Supports n, logprobs/top_logprobs and a trailing assistant message, the
 *    three features the variant strategies depend on; each can be switched off
 *    to test the benchmark's "unsupported" detection.
 * 4. Exposes /metrics with draft/accepted counters, the shape the benchmark
 *    diffs for speculative servers.
 * ==============================================================================
 */

'use strict';

const http = require('http');

const WORDS = 'que tout est prêt pour la réunion de demain matin avec toute l’équipe'.split(' ');
const CHARS_PER_TOKEN = 4;

/**
 * Starts the mock.
 * @param {object} options { prefillMsPerToken, decodeMsPerStep, mtpDepth,
 *   mtpAcceptance, slots, supportsN, supportsLogprobs, port }.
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
		...options
	};
	const stats = { requests: 0, aborted: 0, drafted: 0, accepted: 0, prefillTokens: 0 };
	const bodies = [];
	const slotCache = [];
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

	const generate = async (request, response, body, route) => {
		const promptText =
			route === 'completions'
				? String(body.prompt)
				: body.messages.map((message) => message.content).join('\n');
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
			let bestSlot = 0;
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
			const newTokens = Math.ceil((promptText.length - best) / CHARS_PER_TOKEN);
			stats.prefillTokens += newTokens;
			await sleep(newTokens * config.prefillMsPerToken);
			const n = config.supportsN ? Math.max(1, body.n || 1) : 1;
			const maxTokens = body.max_tokens || 16;
			response.writeHead(200, { 'Content-Type': 'text/event-stream' });
			const id = `mock-${stats.requests}`;
			const send = (payload) => response.write(`data: ${JSON.stringify({ id, ...payload })}\n\n`);
			const produced = new Array(n).fill(0);
			while (!closed && produced.some((count) => count < maxTokens)) {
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
					const choice =
						route === 'completions' ? { index, text } : { index, delta: { content: text } };
					if (produced[index] === 1 && config.supportsLogprobs && body.logprobs) {
						const top = Math.max(1, body.top_logprobs || body.logprobs || 1);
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
			if (!closed) {
				send({
					choices: [],
					usage: {
						prompt_tokens: Math.ceil(promptText.length / CHARS_PER_TOKEN),
						completion_tokens: produced.reduce((sum, count) => sum + count, 0)
					}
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
		const route = request.url === '/v1/completions' ? 'completions' : 'chat/completions';
		let raw = '';
		request.on('data', (chunk) => (raw += chunk));
		request.on('end', () => {
			const body = JSON.parse(raw);
			stats.requests += 1;
			bodies.push(body);
			generate(request, response, body, route).catch((error) => {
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
