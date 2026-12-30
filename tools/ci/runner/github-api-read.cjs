// tools/ci/runner/github-api-read.cjs

/**
 * One authenticated GitHub API read for the CI scripts, repeated only after a
 * server error. The dev run of 2026-11-23 (45271461283) passed every test lane
 * and lost its verdict, and so its prerelease, to one HTTP 502 on a job listing
 * page: a 5xx is transient, any other refusal is final. The macOS build's
 * managed Ollama handoff read its run's job listing through fetch and failed
 * the same way, so the fetch reads repeat through the same delays.
 */
'use strict';

const { execFile, execFileSync } = require('node:child_process');
const fs = require('node:fs');
const { promisify } = require('node:util');

const SERVER_RETRY_DELAYS_MS = [5000, 15000, 30000];
const MAX_ANSWER_BYTES = 4 * 1024 * 1024;

/**
 * The pause before a failed `gh` read is repeated; a refusal that is not a
 * server error, or one past the last pause, is thrown again.
 */
function serverRetryDelay(error, attempt, delays) {
	const detail = String(error.stderr || error.message);
	if (!/HTTP 5\d\d/.test(detail) || attempt >= delays.length) throw error;
	console.error(
		`GitHub server error, read repeated in ${delays[attempt] / 1000} s: ${detail.trim()}`
	);
	return delays[attempt];
}

/**
 * Runs one GitHub read, repeating it only after a server error.
 * @param {() => string} read The read; it throws with gh's stderr on failure.
 * @param {number[]} delays Pauses before each repeat, in milliseconds.
 * @returns {string} The read's output.
 */
function readWithServerRetry(read, delays = SERVER_RETRY_DELAYS_MS) {
	for (let attempt = 0; ; attempt += 1) {
		try {
			return read();
		} catch (error) {
			const delay = serverRetryDelay(error, attempt, delays);
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, delay);
		}
	}
}

/** The asynchronous twin of readWithServerRetry. */
async function retryServerErrors(read, delays = SERVER_RETRY_DELAYS_MS) {
	for (let attempt = 0; ; attempt += 1) {
		try {
			return await read();
		} catch (error) {
			const delay = serverRetryDelay(error, attempt, delays);
			await new Promise((resolve) => setTimeout(resolve, delay));
		}
	}
}

/**
 * Fetches one GitHub API route, repeating it only after a server error or a
 * dropped connection (fetch rejects without a status, or the answer stops
 * before its end).
 * @param {string} route API route, appended to GITHUB_API_URL.
 * @param {object} [ports] Seams for the tests.
 * @param {typeof fetch} [ports.fetch] The fetch to call.
 * @param {number[]} [ports.delays] Pauses before each repeat, in milliseconds.
 * @param {(ms: number) => Promise<void>} [ports.sleep] The pause.
 * @returns {Promise<object>} The parsed answer.
 */
async function fetchGitHubApi(route, ports = {}) {
	const read = ports.fetch || fetch;
	const delays = ports.delays || SERVER_RETRY_DELAYS_MS;
	const sleep = ports.sleep || ((ms) => new Promise((resolve) => setTimeout(resolve, ms)));
	for (let attempt = 0; ; attempt += 1) {
		let response;
		let detail;
		try {
			response = await read(process.env.GITHUB_API_URL + route, {
				headers: {
					Accept: 'application/vnd.github+json',
					Authorization: 'Bearer ' + process.env.GITHUB_TOKEN,
					'X-GitHub-Api-Version': '2022-11-28'
				}
			});
		} catch (error) {
			detail = 'connection failed: ' + error.message;
		}
		// The body comes after the status: a connection cut in between is transient too.
		if (response && response.ok) {
			try {
				return await response.json();
			} catch (error) {
				detail = 'answer cut short: ' + error.message;
			}
		}
		if (response && !detail && response.status < 500)
			throw new Error('GitHub API ' + route + ' answered ' + response.status);
		detail = detail || 'answered ' + response.status;
		if (attempt >= delays.length) throw new Error('GitHub API ' + route + ' ' + detail);
		console.error(
			`GitHub server error, read repeated in ${delays[attempt] / 1000} s: ${route} ${detail}`
		);
		await sleep(delays[attempt]);
	}
}

/**
 * Reads one GitHub API endpoint through the authenticated `gh`.
 * @param {string} endpoint API path.
 * @param {number} maxBuffer Largest accepted answer, in bytes.
 * @returns {object} The parsed answer.
 */
function readGitHubApi(endpoint, maxBuffer = MAX_ANSWER_BYTES) {
	return JSON.parse(
		readWithServerRetry(() =>
			execFileSync('gh', ['api', endpoint], {
				encoding: 'utf8',
				maxBuffer,
				stdio: ['ignore', 'pipe', 'pipe']
			})
		)
	);
}

// Reads in flight at once: GitHub refuses bursts of concurrent requests.
const PARALLEL_READS = 8;

/**
 * Runs an asynchronous read over a list, a few at a time, answers in order.
 * @template A, B
 * @param {A[]} items What to read.
 * @param {(item: A) => Promise<B>} read One read.
 * @returns {Promise<B[]>}
 */
async function readAll(items, read) {
	const answers = new Array(items.length);
	let next = 0;
	const worker = async () => {
		while (next < items.length) {
			const at = next++;
			answers[at] = await read(items[at]);
		}
	};
	await Promise.all(Array.from({ length: Math.min(PARALLEL_READS, items.length) }, worker));
	return answers;
}

/**
 * Reads several GitHub API endpoints side by side through the authenticated
 * `gh`, for a synchronous caller. Each read repeats and refuses as
 * readGitHubApi does; one refusal fails the whole call.
 * @param {string[]} endpoints API paths.
 * @returns {object[]} The parsed answers, in the order asked.
 */
function readGitHubApis(endpoints) {
	if (endpoints.length < 2) return endpoints.map((endpoint) => readGitHubApi(endpoint));
	return JSON.parse(
		execFileSync(process.execPath, [__filename, 'batch'], {
			input: JSON.stringify(endpoints),
			encoding: 'utf8',
			maxBuffer: 1 << 28,
			stdio: ['pipe', 'pipe', 'inherit']
		})
	);
}

/** The child of readGitHubApis: endpoints on stdin, their answers on stdout. */
async function batch() {
	const gh = promisify(execFile);
	const options = { encoding: 'utf8', maxBuffer: MAX_ANSWER_BYTES };
	const endpoints = JSON.parse(fs.readFileSync(0, 'utf8'));
	const answers = await readAll(endpoints, (endpoint) =>
		retryServerErrors(async () => (await gh('gh', ['api', endpoint], options)).stdout)
	);
	process.stdout.write('[' + answers.join(',') + ']');
}

module.exports = {
	readWithServerRetry,
	readGitHubApi,
	readGitHubApis,
	readAll,
	retryServerErrors,
	fetchGitHubApi
};

if (require.main === module)
	batch().catch((error) => {
		console.error(String(error.stderr || error.stack));
		process.exitCode = 1;
	});
