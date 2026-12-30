// tools/test/test-ai-keystroke-bench.cjs

/**
 * ==============================================================================
 * MODULE: AI Keystroke Benchmark Tests
 * DESCRIPTION:
 * Runs {tools}/bench/ai-keystroke against its mock server, without a model, and
 * checks the two things a benchmark can get silently wrong: that it sends the
 * request the app sends (token budget, prompt, variant temperatures, stops),
 * and that each measurement can see what it claims to measure (an aborted
 * request reaches the server, n and logprobs are detected as unsupported,
 * multi-token decoding raises the decode rate and the acceptance, a cached
 * prefix shortens the prefill). It also replays the drivers' cancellation on
 * Ollama's /api/chat: every driver streams through a curl process and cancels
 * by killing it, which must stop the server's work for every candidate in
 * flight, so the next trigger is not queued behind a stale generation.
 * ==============================================================================
 */

'use strict';

const assert = require('assert');
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const BENCH = path.resolve(__dirname, '../bench/ai-keystroke');
const { loadAppConfig, buildRequest } = require(path.join(BENCH, 'lib/app-request.cjs'));
const { runStrategy } = require(path.join(BENCH, 'lib/strategies.cjs'));
const { startMock } = require(path.join(BENCH, 'lib/mock-server.cjs'));
const { wordPrefixes } = require(path.join(BENCH, 'lib/phases.cjs'));
const Bench = require(path.join(BENCH, 'bench.cjs'));
const Report = require(path.join(BENCH, 'lib/report.cjs'));

const app = loadAppConfig();
const results = [];

/**
 * Runs one named async check.
 * @param {string} name
 * @param {Function} body
 */
async function check(name, body) {
	try {
		await body();
		results.push([name, null]);
	} catch (error) {
		results.push([name, error]);
	}
}

/**
 * Streams one Ollama /api/chat request through curl, as the three drivers do
 * (Windows System32 curl.exe, macOS hs.task curl, Linux a curl process group).
 * @param {object} mock startMock() result.
 * @param {object} body The /api/chat body.
 * @returns {Promise<{child: object, firstByte: Promise<number>, started: number}>}
 */
async function curlStream(mock, body) {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-cancel-'));
	const file = path.join(folder, 'body.json');
	fs.writeFileSync(file, JSON.stringify(body));
	const curl =
		process.platform === 'win32'
			? path.join(process.env.SystemRoot || 'C:\\Windows', 'System32', 'curl.exe')
			: 'curl';
	const started = Date.now();
	const child = spawn(
		curl,
		[
			'-s',
			'-N',
			'-X',
			'POST',
			'-H',
			'Content-Type: application/json',
			'--data-binary',
			`@${file}`,
			`${mock.url}/api/chat`
		],
		{
			stdio: ['ignore', 'pipe', 'ignore'],
			detached: process.platform !== 'win32',
			windowsHide: true
		}
	);
	const firstByte = new Promise((resolve, reject) => {
		child.stdout.once('data', () => resolve(Date.now() - started));
		child.once('error', reject);
	});
	child.once('exit', () => fs.rmSync(folder, { recursive: true, force: true }));
	return { child, firstByte, started };
}

/**
 * Kills a curl the way its driver cancels it: the process group on POSIX (Linux
 * kills the group, macOS terminates the task), TerminateProcess on Windows.
 * @param {object} child The curl process.
 * @returns {Promise<void>} Resolves once it exited.
 */
function killCurl(child) {
	const exited = new Promise((resolve) => child.once('exit', resolve));
	if (process.platform === 'win32') child.kill();
	else process.kill(-child.pid, 'SIGTERM');
	return exited;
}

/** The app's Ollama body for one candidate, with a long budget a cancel must cut. */
function ollamaBody(temperature) {
	const built = request('Bonjour Marc, je vous ', 15, 3);
	return {
		model: 'mock',
		messages: built.messages,
		stream: true,
		think: false,
		options: { temperature, num_predict: 400, stop: built.stop }
	};
}

/** Waits until the server saw every disconnect and stopped decoding. */
async function settled(mock, aborted) {
	for (
		let tries = 0;
		tries < 200 && (mock.stats.aborted < aborted || mock.stats.active > 0);
		tries += 1
	)
		await new Promise((resolve) => setTimeout(resolve, 10));
}

/**
 * A run descriptor against a mock.
 * @param {object} mock startMock() result.
 * @param {string} [api] chat or completions.
 * @returns {object}
 */
function runFor(mock, api = 'chat') {
	return {
		endpoint: { baseUrl: `${mock.url}/v1`, apiKey: '', timeoutMs: 60000 },
		api,
		model: 'mock',
		extraBody: {},
		stop: true
	};
}

const request = (buffer, maxWords, variants, api = 'chat') =>
	buildRequest(app, buffer, { profile: 'basic', api, maxWords, variants, language: 'fr' });

async function main() {
	await check('the request carries the app token budget, prompt and stops', async () => {
		const built = request('Bonjour Marc, je vous ', 10, 3);
		// PromptBuilder: max(MIN_MAX_TOKENS=15, words*6+10)
		assert.strictEqual(built.maxTokens, 70);
		assert.strictEqual(request('Bonjour ', 1, 1).maxTokens, 16);
		// The app's shape: the instructions first, the typed text last
		assert.strictEqual(built.messages.length, 2);
		assert.strictEqual(built.messages[0].role, 'system');
		assert.ok(built.messages[0].content.endsWith('User context: '));
		assert.ok(built.messages[0].content.includes('AT MOST 10 words'));
		assert.deepStrictEqual(built.messages[1], { role: 'user', content: 'Bonjour Marc, je vous ' });
		assert.deepStrictEqual(built.stop, app.inference.stop_sequences.line);
		// The shared candidate ladder from the user's 0.1: the low-base step of 0.24
		// from the 0.2 floor (candidate_temperature_vectors.json)
		assert.deepStrictEqual(
			built.temperatures.map((value) => Number(value.toFixed(2))),
			[0.1, 0.44, 0.68]
		);
		const long = 'x'.repeat(app.defaults.llm_context_length + 50);
		assert.strictEqual(request(long, 15, 1).context.length, app.defaults.llm_context_length);
		const completion = request('a'.repeat(400), 15, 1, 'completions');
		assert.strictEqual(completion.prompt.length, 240);
	});

	await check('word triggers fire after each completed word only', async () => {
		assert.deepStrictEqual(wordPrefixes('Je vous  envoie le'), [
			'Je ',
			'Je vous ',
			'Je vous  envoie '
		]);
	});

	await check('sequential, parallel and n strategies send what they claim', async () => {
		const mock = await startMock({ decodeMsPerStep: 1, prefillMsPerToken: 0 });
		try {
			const built = request('Merci pour ton ', 1, 3);
			const sequential = await runStrategy(runFor(mock), built, 'sequential');
			assert.strictEqual(sequential.requests, 3);
			assert.strictEqual(sequential.candidates, 3);
			assert.deepStrictEqual(
				mock.bodies.map((body) => body.temperature),
				built.temperatures
			);
			assert.ok(mock.bodies.every((body) => body.max_tokens === 16 && body.stream === true));
			mock.bodies.length = 0;
			const batched = await runStrategy(runFor(mock), built, 'n');
			assert.strictEqual(mock.bodies.length, 1);
			assert.strictEqual(mock.bodies[0].n, 3);
			assert.strictEqual(batched.candidates, 3);
			assert.strictEqual(batched.unsupported, null);
			assert.ok(batched.allCandidatesMs !== null);
		} finally {
			await mock.close();
		}
		const noN = await startMock({ decodeMsPerStep: 1, supportsN: false });
		try {
			const ignored = await runStrategy(runFor(noN), request('Merci ', 1, 3), 'n');
			assert.match(ignored.unsupported, /1 choice/);
			assert.strictEqual(ignored.allCandidatesMs, null);
		} finally {
			await noN.close();
		}
	});

	await check('the mock refuses a request it would size from untrusted counts', async () => {
		const mock = await startMock({ decodeMsPerStep: 1, prefillMsPerToken: 0 });
		try {
			const post = (body) =>
				fetch(`${mock.url}/v1/chat/completions`, {
					method: 'POST',
					headers: { 'Content-Type': 'application/json' },
					body: typeof body === 'string' ? body : JSON.stringify(body)
				});
			const messages = [{ role: 'user', content: 'Salut' }];
			for (const [field, value] of [
				['n', 1e9],
				['n', 0],
				['max_tokens', 1e9],
				['max_tokens', 2.5],
				['top_logprobs', 1e6]
			]) {
				const refused = await post({ messages, logprobs: true, [field]: value });
				assert.strictEqual(refused.status, 400, `${field}=${value} is refused`);
				assert.match(await refused.text(), new RegExp(field));
			}
			const huge = await post(`{"messages":[],"pad":"${'x'.repeat(2 * 1024 * 1024)}"}`);
			assert.strictEqual(huge.status, 413, 'a body over the cap is refused');
			assert.strictEqual(mock.stats.requests, 0, 'no refused request reaches the slots');
			const served = await post({ messages, n: 2, max_tokens: 2, stream: true });
			assert.strictEqual(served.status, 200);
			await served.text();
		} finally {
			await mock.close();
		}
	});

	await check('branch strategy forks the top first tokens', async () => {
		const mock = await startMock({ decodeMsPerStep: 1 });
		try {
			const branched = await runStrategy(runFor(mock), request('Salut, ', 1, 3), 'branch');
			assert.strictEqual(mock.bodies[0].max_tokens, 1);
			assert.strictEqual(mock.bodies[0].top_logprobs, 3);
			const forks = mock.bodies.slice(1).map((body) => body.messages.at(-1));
			assert.strictEqual(forks.length, 3);
			assert.ok(forks.every((message) => message.role === 'assistant'));
			assert.strictEqual(new Set(forks.map((message) => message.content)).size, 3);
			assert.strictEqual(branched.candidates, 3);
		} finally {
			await mock.close();
		}
		const noLogprobs = await startMock({ decodeMsPerStep: 1, supportsLogprobs: false });
		try {
			const refused = await runStrategy(runFor(noLogprobs), request('Salut, ', 1, 3), 'branch');
			assert.match(refused.unsupported, /top logprob/);
		} finally {
			await noLogprobs.close();
		}
	});

	await check(
		'multi-token decoding raises the decode rate and reports its acceptance',
		async () => {
			const sweep = async (mtpDepth, mtpAcceptance) =>
				Bench.runBenchmark(
					{
						...Bench.defaultOptions(app),
						mock: { decodeMsPerStep: 16, prefillMsPerToken: 0, mtpDepth, mtpAcceptance },
						phases: ['sweep'],
						words: [5],
						strategies: ['single'],
						prefixes: 1
					},
					{}
				);
			const plainReport = await sweep(1, 1);
			// Warm-up, then the previous word's trigger primes the cache, then the timed request
			assert.strictEqual(plainReport.meta.mock.requests, 3);
			const plain = plainReport.summary.sweep[0];
			const mtp = (await sweep(3, 0.5)).summary.sweep[0];
			assert.strictEqual(plain.acceptance, null);
			assert.strictEqual(mtp.acceptance, 0.5);
			assert.ok(
				mtp.decodeTokensPerSecond > plain.decodeTokensPerSecond * 1.5,
				`${mtp.decodeTokensPerSecond} vs ${plain.decodeTokensPerSecond}`
			);
			assert.strictEqual(mtp.tokenSource, 'usage');
		}
	);

	await check('cache phase sees the reused prefix', async () => {
		const report = await Bench.runBenchmark({
			...Bench.defaultOptions(app),
			mock: { decodeMsPerStep: 1, prefillMsPerToken: 2 },
			phases: ['cache'],
			prefixes: 2
		});
		const cache = report.summary.cache;
		assert.strictEqual(cache.samples, 2);
		assert.ok(cache.identicalTtftMs < cache.coldTtftMs, JSON.stringify(cache));
		assert.ok(cache.extendedOverCold < 1, JSON.stringify(cache));
	});

	await check('replay aborts the stale request at the server and writes both reports', async () => {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ai-keystroke-'));
		const sentences = path.join(folder, 'sentences.json');
		fs.writeFileSync(
			sentences,
			JSON.stringify({ sentences: [{ language: 'en', text: 'one two three four five six' }] })
		);
		try {
			const report = await Bench.runBenchmark({
				...Bench.defaultOptions(app),
				mock: { decodeMsPerStep: 15, prefillMsPerToken: 0 },
				phases: ['replay'],
				sentencesFile: sentences,
				keyIntervalMs: 10,
				sentencePauseMs: 0,
				replayWords: 1
			});
			const replay = report.summary.replay;
			assert.strictEqual(replay.triggers, 6);
			assert.ok(replay.abortedShare > 0, JSON.stringify(replay));
			assert.ok(report.meta.mock.aborted > 0, 'the server never saw a disconnect');
			assert.ok(replay.wastedMs > 0);
			const written = Bench.writeReport(report, path.join(folder, 'out'));
			const markdown = fs.readFileSync(written.markdown, 'utf8');
			assert.match(markdown, /## Replay/);
			assert.strictEqual(JSON.parse(fs.readFileSync(written.json, 'utf8')).schema, 1);
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
		}
	});

	await check('killing the curl of every candidate stops the server for all of them', async () => {
		const mock = await startMock({ decodeMsPerStep: 10, prefillMsPerToken: 0, slots: 3 });
		try {
			const built = request('Bonjour Marc, je vous ', 15, 3);
			const streams = [];
			for (const temperature of built.temperatures)
				streams.push(await curlStream(mock, ollamaBody(temperature)));
			await Promise.all(streams.map((stream) => stream.firstByte));
			assert.strictEqual(mock.stats.active, 3, 'the three candidates decode at once');
			await Promise.all(streams.map((stream) => killCurl(stream.child)));
			await settled(mock, 3);
			assert.strictEqual(mock.stats.aborted, 3, 'the server saw every candidate go');
			assert.strictEqual(mock.stats.active, 0, 'and stopped decoding all of them');
			const decodedAtCancel = mock.stats.decodedTokens;
			await new Promise((resolve) => setTimeout(resolve, 100));
			assert.strictEqual(
				mock.stats.decodedTokens,
				decodedAtCancel,
				'nothing is decoded afterwards'
			);
			assert.ok(
				decodedAtCancel < (3 * 400) / 4,
				`${decodedAtCancel} tokens: the budget was cut short`
			);
			assert.deepStrictEqual(
				mock.bodies.map((body) => body.options.temperature).sort((a, b) => a - b),
				built.temperatures,
				'each candidate carries its own temperature of the shared ladder'
			);
		} finally {
			await mock.close();
		}
	});

	await check(
		'a cancel frees the slot: the next trigger is not queued behind the stale one',
		async () => {
			const nextTtft = async (abortOnDisconnect) => {
				const mock = await startMock({
					decodeMsPerStep: 5,
					prefillMsPerToken: 0,
					slots: 1,
					abortOnDisconnect
				});
				try {
					const stale = await curlStream(mock, ollamaBody(0.1));
					await stale.firstByte;
					await killCurl(stale.child);
					const next = await curlStream(mock, ollamaBody(0.1));
					const ttft = await next.firstByte;
					await killCurl(next.child);
					return { ttft, wasted: mock.stats.wastedTokens };
				} finally {
					await mock.close();
				}
			};
			const stopping = await nextTtft(true);
			const continuing = await nextTtft(false);
			// A server that keeps decoding a closed stream (mlx_lm.server) queues the
			// next trigger behind about 400 tokens of nothing; the drivers' kill is
			// the only cancel there is, so it pays only where the server honours it.
			assert.ok(continuing.wasted > 300, `${continuing.wasted} tokens wasted without the abort`);
			assert.ok(stopping.wasted <= 3, `${stopping.wasted} tokens wasted with the abort`);
			assert.ok(
				stopping.ttft * 3 < continuing.ttft,
				`next TTFT ${stopping.ttft} ms after an abort, ${continuing.ttft} ms without`
			);
		}
	);

	await check('the command line rejects incoherent options', async () => {
		assert.throws(() => Bench.parseArgs(['--bogus'], app), /Unknown option/);
		assert.throws(() => Bench.validate(Bench.parseArgs(['--model=x'], app)), /base-url/);
		assert.throws(
			() => Bench.validate(Bench.parseArgs(['--mock', '--strategies=beam'], app)),
			/Unknown strategy/
		);
		assert.throws(
			() => Bench.validate(Bench.parseArgs(['--mock', '--words=0'], app)),
			/whole numbers/
		);
	});

	await check('acceptance is read from draft and accepted counters only', async () => {
		assert.strictEqual(Report.acceptance({ draft_n: 10, draft_n_accepted: 7 }), 0.7);
		assert.strictEqual(Report.acceptance({ accepted: 3 }), null);
		assert.strictEqual(Report.quantile([3, null, 1, 2], 0.5), 2);
	});

	let failed = 0;
	for (const [name, error] of results) {
		if (error) {
			failed += 1;
			console.error(`FAIL ${name}\n  ${error.stack || error}`);
		} else console.log(`ok   ${name}`);
	}
	if (failed) {
		console.error(`${failed} of ${results.length} AI keystroke benchmark checks failed.`);
		process.exit(1);
	}
	console.log(`All ${results.length} AI keystroke benchmark checks passed.`);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
