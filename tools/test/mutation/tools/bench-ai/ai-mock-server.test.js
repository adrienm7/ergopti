// tools/test/mutation/tools/bench-ai/ai-mock-server.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Mock Server Tests
 * DESCRIPTION:
 * bench/ai-keystroke/lib/mock-server.cjs on 127.0.0.1 with its delays
 * recorded instead of waited: the exact streams of its routes, its counters,
 * bounds, slot cache, slot queue and what a disconnect stops.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { createServer } from 'node:http';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load, until } = loader;
const SCRIPT = 'bench/ai-keystroke/lib/mock-server.cjs';
const WORDS = 'que tout est prêt pour la réunion de demain matin avec toute l’équipe'.split(' ');

/**
 * A mock whose sleeps are recorded; `hold` keeps each one until released.
 * @param {object} t The test.
 * @param {object} [options] Options of startMock.
 * @param {{hold?: boolean}} [scheduler]
 */
async function start(t, options, { hold = false } = {}) {
	const sleeps = [];
	const held = [];
	const { startMock } = load(SCRIPT, {
		globals: {
			setTimeout: (resolve, ms) => {
				sleeps.push(ms);
				if (hold) held.push(resolve);
				else setImmediate(resolve);
			}
		}
	}).exports;
	const mock = await startMock(options);
	t.after(() => mock.close());
	const release = async () => {
		await until(() => held.length > 0);
		held.shift()();
	};
	const post = (path, body, signal) =>
		fetch(`${mock.url}${path}`, {
			method: 'POST',
			body: typeof body === 'string' ? body : JSON.stringify(body),
			signal
		});
	return { mock, sleeps, held, release, post };
}

const user = (content) => [{ role: 'user', content }];
const events = (text) =>
	text
		.split('\n\n')
		.filter(Boolean)
		.map((line) => line.replace(/^data: /, ''));
const delta = (index, content, extra = {}) => ({
	id: 'mock-1',
	choices: [{ index, delta: { content }, ...extra }]
});

test('it listens on 127.0.0.1 with fresh counters and default delays', async (t) => {
	const { mock, sleeps, post } = await start(t);
	assert.match(mock.url, /^http:\/\/127\.0\.0\.1:\d+$/);
	assert.deepEqual(mock.stats, {
		requests: 0,
		aborted: 0,
		drafted: 0,
		accepted: 0,
		prefillTokens: 0,
		decodedTokens: 0,
		wastedTokens: 0,
		active: 0
	});
	const body = { messages: user('abcdefghi') };
	const response = await post('/v1/chat/completions', body);
	assert.equal(response.status, 200);
	assert.equal(response.headers.get('content-type'), 'text/event-stream');
	const all = events(await response.text());
	// 9 characters are 3 new tokens at 0.2 ms, then 16 passes of 4 ms.
	assert.equal(sleeps.length, 17);
	assert.ok(Math.abs(sleeps[0] - 0.6) < 1e-9);
	assert.deepEqual(sleeps.slice(1), Array(16).fill(4));
	assert.equal(all.length, 18);
	assert.equal(all.at(-1), '[DONE]');
	assert.deepEqual(JSON.parse(all.at(-2)), {
		id: 'mock-1',
		choices: [],
		usage: { prompt_tokens: 3, completion_tokens: 16 }
	});
	assert.deepEqual(JSON.parse(all[0]), delta(0, ' que'));
	assert.deepEqual(JSON.parse(all[13]), delta(0, ' que'), 'the words cycle');
	assert.deepEqual(JSON.parse(all[15]), delta(0, ' est', { finish_reason: 'length' }));
	assert.deepEqual(mock.bodies, [body]);
	assert.deepEqual(mock.stats, {
		requests: 1,
		aborted: 0,
		drafted: 0,
		accepted: 0,
		prefillTokens: 3,
		decodedTokens: 16,
		wastedTokens: 0,
		active: 0
	});
});

test('drafted tokens are verified several per pass, cut at the budget, per choice', async (t) => {
	const { mock, post } = await start(t, {
		mtpDepth: 4,
		mtpAcceptance: 0.5,
		prefillMsPerToken: 3,
		decodeMsPerStep: 7
	});
	const response = await post('/v1/chat/completions', {
		n: 2,
		max_tokens: 5,
		logprobs: true,
		messages: user('a')
	});
	const all = events(await response.text())
		.slice(0, -2)
		.map((line) => JSON.parse(line));
	// 1 + round(3 * 0.5) = 3 tokens in the first pass, the 2 left in the second.
	assert.deepEqual(all, [
		delta(0, ' que tout est'),
		delta(1, ' tout est prêt'),
		delta(0, ' prêt pour', { finish_reason: 'length' }),
		delta(1, ' pour la', { finish_reason: 'length' })
	]);
	assert.equal(mock.stats.drafted, 6);
	assert.equal(mock.stats.accepted, 4);
	assert.equal(mock.stats.decodedTokens, 10);
});

test('the first token carries logprobs when asked and supported', async (t) => {
	const { post } = await start(t);
	const first = async (path, body) =>
		JSON.parse(events(await (await post(path, body)).text())[0]).choices[0];
	const tops = (count) =>
		WORDS.slice(0, count).map((word, rank) => ({
			token: ` ${word}`,
			logprob: rank === 0 ? 0 : -rank
		}));
	const chat = await first('/v1/chat/completions', {
		messages: user('a'),
		max_tokens: 2,
		logprobs: true,
		top_logprobs: 3
	});
	assert.deepEqual(chat.logprobs, { content: [{ token: ' que', top_logprobs: tops(3) }] });
	const legacy = await first('/v1/completions', { prompt: 'a', max_tokens: 2, logprobs: 2 });
	assert.deepEqual(legacy.logprobs.content[0].top_logprobs, tops(2));
	assert.equal(legacy.text, ' que');
	assert.equal('delta' in legacy, false);
	const one = await first('/v1/chat/completions', {
		messages: user('a'),
		max_tokens: 1,
		logprobs: true
	});
	assert.equal(one.logprobs.content[0].top_logprobs.length, 1);
	const none = await first('/v1/chat/completions', { messages: user('a'), max_tokens: 2 });
	assert.equal('logprobs' in none, false);
	const second = events(
		await (
			await post('/v1/chat/completions', { messages: user('a'), max_tokens: 2, logprobs: true })
		).text()
	);
	assert.equal('logprobs' in JSON.parse(second[1]).choices[0], false);
	const off = await start(t, { supportsLogprobs: false, supportsN: false });
	const response = await off.post('/v1/chat/completions', {
		messages: user('a'),
		max_tokens: 1,
		logprobs: true,
		n: 3
	});
	const all = events(await response.text());
	assert.equal(all.length, 3, 'one choice without n');
	assert.equal('logprobs' in JSON.parse(all[0]).choices[0], false);
});

test('the Ollama route streams NDJSON lines and a final count', async (t) => {
	const { mock, post } = await start(t);
	const body = {
		model: 'o',
		messages: user('abcde'),
		options: { num_predict: 2 },
		n: 4,
		max_tokens: 9
	};
	const response = await post('/api/chat', body);
	assert.equal(response.headers.get('content-type'), 'application/x-ndjson');
	const line = (content) =>
		JSON.stringify({ model: 'o', message: { role: 'assistant', content }, done: false });
	const done = {
		model: 'o',
		done: true,
		done_reason: 'length',
		prompt_eval_count: 2,
		eval_count: 2
	};
	assert.equal(
		await response.text(),
		`${line(' que')}\n${line(' tout')}\n${JSON.stringify(done)}\n`
	);
	const whole = await post('/api/chat', { ...body, stream: false });
	assert.equal(
		await whole.text(),
		`${JSON.stringify({ ...done, message: { role: 'assistant', content: ' que tout' } })}\n`
	);
	const plain = await post('/api/chat', { model: 'o', messages: user('a') });
	assert.equal((await plain.text()).split('\n').length, 18, '16 tokens by default');
	assert.equal(mock.stats.requests, 3);
});

test('an OpenAI route streams even when « stream » is false', async (t) => {
	const { post } = await start(t);
	const response = await post('/v1/other', { messages: user('a'), max_tokens: 1, stream: false });
	assert.equal(events(await response.text()).length, 3);
});

test('the slot cache charges only the characters not shared with the last prompt', async (t) => {
	const { mock, post } = await start(t);
	const ask = async (path, body) => (await post(path, { max_tokens: 1, ...body })).text();
	await ask('/v1/chat/completions', { messages: [{ content: 'abcd' }, { content: 'efgh' }] });
	assert.equal(mock.stats.prefillTokens, 3, 'the messages joined by a line feed');
	await ask('/v1/completions', { prompt: 'abcd\nefgh' });
	assert.equal(mock.stats.prefillTokens, 3);
	await ask('/v1/completions', { prompt: 'abcd\nefghijklm' });
	assert.equal(mock.stats.prefillTokens, 5);
	await ask('/v1/completions', { prompt: 'zzzzzzzz' });
	assert.equal(mock.stats.prefillTokens, 7);
	await ask('/v1/completions', { prompt: 1234567 });
	assert.equal(mock.stats.prefillTokens, 9);
});

test('with several slots a prompt extending the last one is charged its extension', async (t) => {
	const { mock, post } = await start(t, { slots: 2 });
	const ask = async (prompt) => (await post('/v1/completions', { prompt, max_tokens: 1 })).text();
	await ask('a'.repeat(40));
	await ask('a'.repeat(40) + 'b'.repeat(4));
	assert.equal(mock.stats.prefillTokens, 11);
});

test('an empty slot shares nothing with the first prompt', async (t) => {
	const { mock, post } = await start(t);
	await (await post('/v1/completions', { prompt: 'Stryker was here!', max_tokens: 1 })).text();
	assert.equal(mock.stats.prefillTokens, 5);
});

test('one slot serves one request at a time, a second waits its turn', async (t) => {
	const { mock, sleeps, release, held, post } = await start(t, { slots: 1 }, { hold: true });
	const first = post('/v1/completions', { prompt: 'aaaa', max_tokens: 1 });
	await until(() => held.length === 1);
	const second = post('/v1/completions', { prompt: 'bbbb', max_tokens: 1 });
	await until(() => mock.stats.requests === 2);
	await new Promise((resolve) => setTimeout(resolve, 20));
	assert.equal(sleeps.length, 1, 'the second is queued');
	await release();
	await release();
	await (await first).text();
	await release();
	await release();
	await (await second).text();
	// The queue is empty again: the slot is free for a third.
	const third = post('/v1/completions', { prompt: 'cccc', max_tokens: 1 });
	await release();
	await release();
	await (await third).text();
	assert.equal(mock.stats.decodedTokens, 3);
});

test('two slots serve two at once and queue the third', async (t) => {
	const { mock, sleeps, held, release, post } = await start(t, { slots: 2 }, { hold: true });
	const all = [1, 2, 3].map(() => post('/v1/completions', { prompt: 'a', max_tokens: 1 }));
	await until(() => mock.stats.requests === 3 && held.length === 2);
	await new Promise((resolve) => setTimeout(resolve, 20));
	assert.equal(sleeps.length, 2);
	for (let step = 0; step < 6; step++) await release();
	for (const response of all) await (await response).text();
});

for (const abortOnDisconnect of [true, false])
	test(`a disconnect ${abortOnDisconnect ? 'stops' : 'does not stop'} decoding`, async (t) => {
		// The default is to stop, as Ollama and llama.cpp do.
		const chosen = abortOnDisconnect ? {} : { abortOnDisconnect };
		const { mock, release, held, post } = await start(
			t,
			{ ...chosen, mtpDepth: 2 },
			{ hold: true }
		);
		const controller = new AbortController();
		const pending = post(
			'/v1/chat/completions',
			{ messages: user('a'), max_tokens: 6 },
			controller.signal
		);
		await release();
		await release();
		const response = await pending;
		await until(() => mock.stats.decodedTokens === 2);
		assert.equal(mock.stats.active, 1);
		controller.abort();
		await assert.rejects(response.text());
		await until(() => mock.stats.aborted === 1);
		await release();
		if (!abortOnDisconnect) await release();
		await until(() => mock.stats.active === 0);
		assert.equal(held.length, 0);
		assert.equal(mock.stats.decodedTokens, abortOnDisconnect ? 4 : 6);
		assert.equal(mock.stats.wastedTokens, abortOnDisconnect ? 2 : 4);
		assert.equal(mock.stats.aborted, 1);
	});

test('metrics and models are answered to GET only', async (t) => {
	const { mock, post } = await start(t, { mtpDepth: 3 });
	await (await post('/v1/chat/completions', { messages: user('a'), max_tokens: 3 })).text();
	const metrics = await fetch(`${mock.url}/metrics`);
	assert.equal(metrics.status, 200);
	assert.equal(metrics.headers.get('content-type'), 'text/plain');
	assert.equal(
		await metrics.text(),
		'mock_requests_total 1\nmock_mtp_draft_tokens_total 2\nmock_mtp_accepted_tokens_total 2\n'
	);
	const models = await fetch(`${mock.url}/v1/models`);
	assert.equal(models.status, 200);
	assert.equal(models.headers.get('content-type'), 'application/json');
	assert.deepEqual(await models.json(), { data: [{ id: 'mock' }] });
	for (const path of ['/metrics', '/v1/models'])
		assert.equal((await post(path, {})).status, 500, path);
	for (const path of ['/other', '/v1/completions'])
		assert.equal((await fetch(`${mock.url}${path}`)).status, 400, path);
});

test('counts outside their bounds are refused with their name', async (t) => {
	const { mock, post } = await start(t, { decodeMsPerStep: 0 });
	const refused = async (path, body, message) => {
		const response = await post(path, body);
		assert.equal(response.status, 400, message);
		assert.equal(response.headers.get('content-type'), 'text/plain');
		assert.equal(await response.text(), message);
	};
	const chat = '/v1/chat/completions';
	await refused(chat, { n: 65 }, 'n must be an integer from 1 to 64, got 65');
	await refused(chat, { n: 0 }, 'n must be an integer from 1 to 64, got 0');
	await refused(chat, { n: '2' }, 'n must be an integer from 1 to 64, got "2"');
	await refused(
		chat,
		{ max_tokens: 4097 },
		'max_tokens must be an integer from 1 to 4096, got 4097'
	);
	await refused(
		'/api/chat',
		{ options: { num_predict: 4097 } },
		'options.num_predict must be an integer from 1 to 4096, got 4097'
	);
	await refused(chat, { top_logprobs: 21 }, 'top_logprobs must be an integer from 1 to 20, got 21');
	await refused(chat, { logprobs: 21 }, 'top_logprobs must be an integer from 1 to 20, got 21');
	await refused(chat, 'null', 'the body must be a JSON object');
	await refused(chat, '3', 'the body must be a JSON object');
	const broken = await post(chat, '{');
	assert.equal(broken.status, 400);
	assert.equal(mock.stats.requests, 0);
	assert.deepEqual(mock.bodies, []);
	const messages = user('a');
	const edge = await post(chat, {
		messages,
		n: 64,
		max_tokens: 1,
		logprobs: true,
		top_logprobs: 20
	});
	assert.equal(edge.status, 200);
	assert.equal(events(await edge.text()).length, 66);
	const nulls = await post(chat, { messages, n: null, max_tokens: null });
	assert.equal(events(await nulls.text()).length, 18);
	const long = await post(chat, { messages, max_tokens: 4096 });
	assert.equal(long.status, 200);
	await long.body.cancel();
});

test('a body over one mebibyte is refused, one of exactly that size is read', async (t) => {
	const { mock, post } = await start(t);
	const sized = (bytes) => {
		const frame = JSON.stringify({ prompt: '', max_tokens: 1 });
		return frame.replace('""', `"${'x'.repeat(bytes - frame.length)}"`);
	};
	const exact = await post('/v1/completions', sized(1024 * 1024));
	assert.equal(exact.status, 200);
	await exact.text();
	const over = await post('/v1/completions', sized(1024 * 1024 + 1));
	assert.equal(over.status, 413);
	assert.equal(await over.text(), 'a body over 1048576 bytes');
	const huge = await post('/v1/completions', sized(3 * 1024 * 1024));
	assert.equal(huge.status, 413);
	assert.equal(mock.stats.requests, 1);
});

test('a request that cannot be generated answers 500 and frees nothing it lacks', async (t) => {
	const { post } = await start(t);
	const response = await post('/v1/chat/completions', {});
	assert.equal(response.status, 500);
	assert.match(await response.text(), /^TypeError/);
	const next = await post('/v1/chat/completions', { messages: user('a'), max_tokens: 1 });
	assert.equal(next.status, 200);
	await next.text();
});

test('the asked port is used', async (t) => {
	const first = await start(t);
	const port = Number(new URL(first.mock.url).port);
	await first.mock.close();
	const again = await start(t, { port });
	assert.equal(new URL(again.mock.url).port, String(port));
});

test('closing ends the open connections', async (t) => {
	const { mock, held, release, post } = await start(t, {}, { hold: true });
	const pending = post('/v1/completions', { prompt: 'a', max_tokens: 2 });
	await release();
	await release();
	const response = await pending;
	let closed = false;
	mock.close().then(() => (closed = true));
	await assert.rejects(response.text());
	await until(() => closed);
	held.shift()?.();
});

test('it is reachable from this machine only', async (t) => {
	const servers = [];
	const http = {
		createServer: (handler) => {
			const server = createServer(handler);
			servers.push(server);
			return server;
		}
	};
	const mock = await load(SCRIPT, { stubs: { http } }).exports.startMock();
	t.after(() => mock.close());
	assert.equal(servers[0].address().address, '127.0.0.1');
});

test('a failure after the stream has started ends the response with the error', async (t) => {
	let sleeps = 0;
	const { startMock } = load(SCRIPT, {
		globals: {
			setTimeout: (resolve) => {
				sleeps += 1;
				if (sleeps > 2) throw new Error('clock gone');
				setImmediate(resolve);
			}
		}
	}).exports;
	const mock = await startMock({});
	t.after(() => mock.close());
	const response = await fetch(`${mock.url}/v1/chat/completions`, {
		method: 'POST',
		body: JSON.stringify({ messages: user('a'), max_tokens: 50, stream: true }),
		signal: AbortSignal.timeout(5000)
	});
	assert.equal(response.status, 200);
	assert.match(await response.text(), /clock gone$/);
});
