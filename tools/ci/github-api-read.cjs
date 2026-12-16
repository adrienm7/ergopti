// tools/ci/github-api-read.cjs

/**
 * One authenticated GitHub API read for the CI scripts, repeated only after a
 * server error. The dev run of 2026-11-23 (45271461283) passed every test lane
 * and lost its verdict, and so its prerelease, to one HTTP 502 on a job listing
 * page: a 5xx is transient, any other refusal is final. The macOS build's
 * managed Ollama handoff read its run's job listing through fetch and failed
 * the same way, so the fetch reads repeat through the same delays.
 */
'use strict';

const { execFileSync } = require('node:child_process');

const SERVER_RETRY_DELAYS_MS = [5000, 15000, 30000];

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
			const detail = String(error.stderr || error.message);
			if (!/HTTP 5\d\d/.test(detail) || attempt >= delays.length) throw error;
			console.error(
				`GitHub server error, read repeated in ${delays[attempt] / 1000} s: ${detail.trim()}`
			);
			Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, delays[attempt]);
		}
	}
}

/**
 * Fetches one GitHub API route, repeating it only after a server error or a
 * dropped connection (fetch rejects without a status).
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
		if (response && response.ok) return response.json();
		if (response && response.status < 500)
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
function readGitHubApi(endpoint, maxBuffer = 4 * 1024 * 1024) {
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

module.exports = { readWithServerRetry, readGitHubApi, fetchGitHubApi };
