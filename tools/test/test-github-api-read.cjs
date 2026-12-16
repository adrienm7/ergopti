// tools/test/test-github-api-read.cjs

/**
 * ==============================================================================
 * MODULE: GitHub API Read Retry Test
 * DESCRIPTION:
 * Holds the shared GitHub API reader of the CI scripts to its bounded retry:
 * a 5xx answer or a dropped connection is read again after each pause, any
 * other refusal fails at once, and the last failure is reported once the
 * pauses run out. The macOS build's managed
 * Ollama handoff failed on one 502 of its job listing before it read through
 * this helper, so no CI script fetches the API by hand any more.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { readWithServerRetry, fetchGitHubApi } = require('../ci/github-api-read.cjs');

const repoPaths = require('../lib/repo-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;

/**
 * Builds a fetch that answers `answers` in order: a number is an HTTP status,
 * an Error a dropped connection.
 * @param {Array<number|Error>} answers The answers.
 * @returns {{fetch: Function, calls: string[]}} The fake and its call log.
 */
function scripted(answers) {
	const calls = [];
	return {
		calls,
		fetch: async (url) => {
			calls.push(url);
			const answer = answers[calls.length - 1];
			if (answer instanceof Error) throw answer;
			return { ok: answer < 300, status: answer, json: async () => ({ answer }) };
		}
	};
}

async function main() {
	process.env.GITHUB_API_URL = 'https://api.invalid';
	const pauses = [];
	const ports = (fake) => ({
		fetch: fake.fetch,
		delays: [1, 2],
		sleep: async (ms) => pauses.push(ms)
	});

	// One 502, as the handoff met, then the listing.
	const recovered = scripted([502, 200]);
	assert.deepEqual(await fetchGitHubApi('/repos/o/r/actions/runs/1/jobs', ports(recovered)), {
		answer: 200
	});
	assert.deepEqual(recovered.calls, [
		'https://api.invalid/repos/o/r/actions/runs/1/jobs',
		'https://api.invalid/repos/o/r/actions/runs/1/jobs'
	]);

	// A dropped connection is transient too.
	const reset = scripted([new TypeError('fetch failed'), 200]);
	assert.deepEqual(await fetchGitHubApi('/x', ports(reset)), { answer: 200 });

	// A refusal is final: no second read.
	const refused = scripted([404, 200]);
	await assert.rejects(fetchGitHubApi('/x', ports(refused)), /answered 404/);
	assert.equal(refused.calls.length, 1);

	// The pauses are bounded: three reads, then the last error.
	const down = scripted([503, 502, 500, 200]);
	await assert.rejects(fetchGitHubApi('/x', ports(down)), /answered 500/);
	assert.equal(down.calls.length, 3);

	// The gh reader keeps the same rule.
	let reads = 0;
	const failing = () => {
		reads += 1;
		const error = new Error('gh failed');
		error.stderr = reads === 1 ? 'HTTP 502: Bad Gateway' : 'HTTP 404: Not Found';
		throw error;
	};
	assert.throws(() => readWithServerRetry(failing, [1, 1]), /gh failed/);
	assert.equal(reads, 2, 'a 502 is read again, a 404 is not');

	// No CI script fetches the API outside the shared reader.
	const reader = require('../lib/repo-paths.cjs').rel('tools.ci', 'github-api-read.cjs');
	const byHand = execFileSync(
		'git',
		['ls-files', '-z', '--', repoPaths.rel('tools.ci'), repoPaths.rel('tools.build')],
		{
			cwd: ROOT,
			encoding: 'utf8'
		}
	)
		.split('\0')
		.filter((file) => /\.c?js$/.test(file) && file !== reader)
		.filter((file) =>
			/fetch\(\s*process\.env\.GITHUB_API_URL/.test(fs.readFileSync(path.join(ROOT, file), 'utf8'))
		);
	assert.deepEqual(byHand, [], 'read the GitHub API through the shared github-api-read.cjs reader');
	console.log('[OK] GitHub API reads repeat server errors with a bounded backoff.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
