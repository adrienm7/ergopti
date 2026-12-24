// tools/test/mutation/tools/bench-ai/ai-client.test.js

/**
 * ==============================================================================
 * MODULE: AI Benchmark Streaming Client Tests
 * DESCRIPTION:
 * tools/bench/ai-keystroke/lib/client.cjs with a fake fetch, clock and timers:
 * the request it sends, how it reads the stream, its timing record, aborts and
 * timeouts, the metrics scrape and the counter delta.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import loader from '../lib/load.cjs';

const { load } = loader;
const SCRIPT = 'bench/ai-keystroke/lib/client.cjs';

/**
 * The client with its outside world faked.
 * @param {(url: string, init: object) => Promise<object>} fetch
 */
function client(fetch) {
	const world = { clock: 1000, timers: [], cleared: [] };
	const api = load(SCRIPT, {
		stubs: { perf_hooks: { performance: { now: () => world.clock } } },
		globals: {
			fetch,
			setTimeout: (run, ms) => {
				world.timers.push({ run, ms });
				return `timer ${world.timers.length}`;
			},
			clearTimeout: (id) => world.cleared.push(id)
		}
	}).exports;
	return { ...api, world };
}

/** A streamed response of byte chunks, the clock moving 10 ms before each. */
function streamed(world, chunks) {
	return {
		ok: true,
		body: (async function* () {
			for (const chunk of chunks) {
				world.clock += 10;
				yield Buffer.from(chunk);
			}
		})()
	};
}

const data = (event) => `data: ${JSON.stringify(event)}\n`;
const endpoint = { baseUrl: 'http://h/v1/', apiKey: 'k', timeoutMs: 1234 };
const blank = {
	ok: true,
	aborted: false,
	error: null,
	ttftMs: null,
	totalMs: 0,
	choiceEndMs: {},
	texts: {},
	deltas: 0,
	reasoningDeltas: 0,
	completionTokens: 0,
	promptTokens: null,
	tokenSource: 'deltas',
	spec: {},
	timings: null,
	logprobs: null
};

test('the request is a streamed POST with usage, and authorised when there is a key', async () => {
	const calls = [];
	const { streamRequest, world } = client(async (url, init) => {
		calls.push({ url, init });
		return streamed(world, []);
	});
	assert.deepEqual(
		await streamRequest(endpoint, 'chat/completions', { model: 'm', stream: false }),
		blank
	);
	await streamRequest({ baseUrl: 'http://h//x', apiKey: '', timeoutMs: 1 }, 'completions', {});
	const [first, second] = calls;
	assert.equal(first.url, 'http://h/v1/chat/completions');
	assert.equal(second.url, 'http://h//x/completions');
	assert.equal(first.init.method, 'POST');
	assert.deepEqual(first.init.headers, {
		'Content-Type': 'application/json',
		Authorization: 'Bearer k'
	});
	assert.deepEqual(second.init.headers, { 'Content-Type': 'application/json' });
	assert.deepEqual(JSON.parse(first.init.body), {
		model: 'm',
		stream: true,
		stream_options: { include_usage: true }
	});
	assert.equal(first.init.signal.aborted, false);
	assert.deepEqual(
		world.timers.map((timer) => timer.ms),
		[1234, 1]
	);
	assert.deepEqual(world.cleared, ['timer 1', 'timer 2']);
});

test('the stream is read line by line across chunks, with times from the start', async () => {
	const accent = Buffer.from(data({ choices: [{ delta: { content: 'é' } }] }));
	const cut = accent.indexOf(0xc3) + 1;
	const { streamRequest, world } = client(async () =>
		streamed(world, [
			`: comment\nevent: x\n  ${data({ choices: [{ index: 1, delta: { role: 'a' } }] })}data: nope\ndata: [DONE]\n`,
			accent.subarray(0, cut),
			accent.subarray(cut),
			data({
				choices: [
					{ index: 0, delta: { content: 'b' }, finish_reason: 'stop' },
					{ index: 1, text: 'c' }
				]
			}),
			data({ choices: [{ index: 1, delta: { content: '' }, finish_reason: 'length' }] }),
			'data: {"choices":[{"text":"unfinished"}]}'
		])
	);
	const record = await streamRequest(endpoint, 'r', {});
	assert.equal(record.ttftMs, 30);
	assert.deepEqual(record.texts, { 0: 'éb', 1: 'c' });
	assert.equal(record.deltas, 3);
	assert.equal(record.completionTokens, 3);
	assert.deepEqual(record.choiceEndMs, { 0: 40, 1: 50 });
	assert.equal(record.totalMs, 60);
	assert.equal(record.error, null);
});

test('usage, timings, reasoning, logprobs and speculative fields are kept', async () => {
	const { streamRequest, world } = client(async () =>
		streamed(world, [
			data({ choices: [{ delta: { reasoning_content: 'a' }, logprobs: null }] }),
			data({ choices: [{ delta: { reasoning: 'b' }, logprobs: { first: 1 } }] }),
			data({ choices: [{ logprobs: { second: 2 } }] }),
			data({ usage: { completion_tokens: 7, prompt_tokens: 11, details: { accepted_tokens: 2 } } }),
			data({ usage: { completion_tokens: '9', prompt_tokens: '9' } }),
			data({ timings: { draft_n: 5 }, mtp: 'on' }),
			data({ other: 1 })
		])
	);
	const record = await streamRequest(endpoint, 'r', {});
	assert.equal(record.reasoningDeltas, 2);
	assert.deepEqual(record.logprobs, { first: 1 });
	assert.equal(record.completionTokens, 7);
	assert.equal(record.tokenSource, 'usage');
	assert.equal(record.promptTokens, 11);
	assert.deepEqual(record.timings, { draft_n: 5 });
	assert.deepEqual(record.spec, {
		'details.accepted_tokens': 2,
		draft_n: 5,
		'timings.draft_n': 5,
		mtp: 'on'
	});
	assert.equal(record.ttftMs, null);
	assert.deepEqual(record.texts, {});
	assert.deepEqual(record.choiceEndMs, {});
});

test('blank and indented lines are read, lines without « data: » are not', async () => {
	const text = (value) => data({ choices: [{ text: value }] });
	const { streamRequest, world } = client(async () =>
		streamed(world, [
			`\n\n${text('a')}\n  ${text('b')}${text('c')}`,
			'xxxx:{"choices":[{"text":"no"}]}\n'
		])
	);
	assert.deepEqual((await streamRequest(endpoint, 'r', {})).texts, { 0: 'abc' });
});

test('a refused request reports its status and the start of its body', async () => {
	const { streamRequest, world } = client(async () => ({
		ok: false,
		status: 503,
		text: async () => `${'x'.repeat(200)}tail`
	}));
	const record = await streamRequest(endpoint, 'r', {});
	assert.equal(record.error, `HTTP 503: ${'x'.repeat(200)}`);
	assert.equal(record.ok, false);
	assert.equal(record.completionTokens, 0);
	assert.deepEqual(world.cleared, ['timer 1']);
});

/** A fetch that ends only when its signal aborts. */
const hanging = (url, init) =>
	new Promise((resolve, reject) => {
		const fail = () => reject(new Error('aborted by signal'));
		if (init.signal.aborted) fail();
		else init.signal.addEventListener('abort', fail, { once: true });
	});

test('an abort of the caller is an abort, a timer expiry is a timeout', async () => {
	for (const already of [false, true]) {
		const { streamRequest } = client(hanging);
		const controller = new AbortController();
		if (already) controller.abort();
		const pending = streamRequest(endpoint, 'r', {}, controller.signal);
		if (!already) controller.abort();
		const record = await pending;
		assert.equal(record.aborted, true, `already ${already}`);
		assert.equal(record.error, null);
		assert.equal(record.ok, false);
	}
	for (const signal of [undefined, new AbortController().signal]) {
		const slow = client(hanging);
		const pending = slow.streamRequest(endpoint, 'r', {}, signal);
		slow.world.timers[0].run();
		const record = await pending;
		assert.equal(record.error, 'timeout');
		assert.equal(record.aborted, false);
	}
});

test('the caller signal is listened to once and released', async () => {
	const seen = [];
	const signal = {
		aborted: false,
		addEventListener: (...all) => seen.push(['add', ...all]),
		removeEventListener: (...all) => seen.push(['remove', ...all])
	};
	const { streamRequest, world } = client(async () => streamed(world, []));
	await streamRequest(endpoint, 'r', {}, signal);
	const [add, remove] = seen;
	assert.deepEqual([add[0], add[1], add[3]], ['add', 'abort', { once: true }]);
	assert.deepEqual([remove[0], remove[1]], ['remove', 'abort']);
	assert.equal(remove[2], add[2]);
});

test('any other failure is named, even beside a live caller signal', async () => {
	for (const [thrown, shown] of [
		[new Error('refused'), 'refused'],
		['bare', 'bare']
	]) {
		const { streamRequest } = client(async () => {
			throw thrown;
		});
		const record = await streamRequest(endpoint, 'r', {}, new AbortController().signal);
		assert.equal(record.error, shown);
		assert.equal(record.aborted, false);
	}
});

test('speculative fields are copied one level deep, numbers and strings only', () => {
	const { collectSpecFields } = client(null);
	const into = { kept: 1 };
	collectSpecFields(
		{
			Draft: 1,
			ACCEPT_name: 'x',
			mtp: true,
			spec: null,
			plain: 3,
			group: { inner_draft: 2, accept: 'no', other: 4 },
			specObject: { a: 1, mtp: 5 },
			accepted: [1, 2]
		},
		into
	);
	assert.deepEqual(into, {
		kept: 1,
		Draft: 1,
		ACCEPT_name: 'x',
		'group.inner_draft': 2,
		'specObject.mtp': 5
	});
	for (const source of [undefined, null, 'draft', 5]) {
		const empty = {};
		collectSpecFields(source, empty);
		assert.deepEqual(empty, {});
	}
});

test('metrics are read from JSON, flattened to dotted numbers', async () => {
	const { scrapeMetrics } = client(async (url) => {
		assert.equal(url, 'http://m');
		return { ok: true, text: async () => '{"a":1,"b":{"c":2,"d":"x","e":null},"f":[3],"g":true}' };
	});
	assert.deepEqual(await scrapeMetrics('http://m'), { a: 1, 'b.c': 2, 'f.0': 3 });
});

test('metrics are read from Prometheus text, comments and other lines skipped', async () => {
	const text =
		'# HELP draft 1\n#x 9\n\ndraft_total  12\nrate -1.5e+2 1700\nbad line\n x 3\nlabel{a="b"} 4\n';
	const { scrapeMetrics } = client(async () => ({ ok: true, text: async () => text }));
	assert.deepEqual(await scrapeMetrics('u'), { draft_total: 12, rate: -150, 'label{a="b"}': 4 });
	const failing = client(async () => ({ ok: false, status: 404 }));
	await assert.rejects(failing.scrapeMetrics('http://m'), {
		message: 'metrics http://m: HTTP 404'
	});
});

test('the delta keeps the speculative counters that changed', () => {
	const { specDelta } = client(null);
	assert.deepEqual(
		specDelta(
			{ draft: 1, accept: 5, mtp: '1', spec_same: 4, requests: 1 },
			{ draft: 4, accept: 4, mtp: 3, spec_same: 4, requests: 9, spec_new: 2 }
		),
		{ draft: 3, accept: -1 }
	);
});
