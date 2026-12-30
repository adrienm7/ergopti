// tools/test/test-github-api-read-limits.cjs

/**
 * ==============================================================================
 * MODULE: GitHub API Read Limit Tests
 * DESCRIPTION:
 * Holds the pauses, the messages, the request and the size limit of the shared
 * GitHub reader that every CI verdict reads through.
 *
 * ROOT CAUSE ENCODED:
 * The retry tests passed their own pauses and ports, so the values the pipeline
 * really runs with had no test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const SCRIPT = require.resolve('../ci/runner/github-api-read.cjs');
const { spawnSync, execFileSync } = childProcess;
const commands = [];
childProcess.execFileSync = (command, args, options) => {
	commands.push([command, args]);
	return execFileSync(command, args, options);
};
const Read = require(SCRIPT);
childProcess.execFileSync = execFileSync;

const PAUSES = [5000, 15000, 30000];

/** Runs the action while nothing really waits, and returns the pauses asked for. */
async function pausesOf(action) {
	const real = { wait: Atomics.wait, timeout: global.setTimeout, error: console.error };
	const pauses = [];
	const said = [];
	Atomics.wait = (view, index, value, ms) => {
		assert.equal(view[index], value, 'the pause holds until its time is up');
		pauses.push(ms);
	};
	global.setTimeout = (resolve, ms) => {
		pauses.push(ms);
		resolve();
	};
	console.error = (line) => said.push(line);
	try {
		await action();
	} finally {
		Atomics.wait = real.wait;
		global.setTimeout = real.timeout;
		console.error = real.error;
	}
	return { pauses, said };
}

const serverError = () => {
	throw Object.assign(new Error('gh failed'), { stderr: 'HTTP 503: unavailable\n' });
};
const repeated = PAUSES.map(
	(ms) => `GitHub server error, read repeated in ${ms / 1000} s: HTTP 503: unavailable`
);

async function ghReadsPauseAndSaySo() {
	const sync = await pausesOf(() =>
		assert.throws(() => Read.readWithServerRetry(serverError), /gh failed/)
	);
	assert.deepEqual(sync, { pauses: PAUSES, said: repeated });
	const later = await pausesOf(() =>
		assert.rejects(
			Read.retryServerErrors(async () => serverError()),
			/gh failed/
		)
	);
	assert.deepEqual(later, { pauses: PAUSES, said: repeated });
	// A failure that names no stderr is read from its message.
	const bare = await pausesOf(() =>
		assert.throws(
			() =>
				Read.readWithServerRetry(() => {
					throw new Error('HTTP 502 bare');
				}, [1000]),
			/bare/
		)
	);
	assert.deepEqual(bare.said, ['GitHub server error, read repeated in 1 s: HTTP 502 bare']);
}

async function fetchSendsTheTokenAndStops() {
	process.env.GITHUB_API_URL = 'https://api.invalid';
	process.env.GITHUB_TOKEN = 'planted';
	const requests = [];
	const realFetch = global.fetch;
	const answer = (status) => async (url, options) => {
		requests.push([url, options]);
		return { ok: status < 300, status, json: async () => ({ status }) };
	};
	try {
		global.fetch = answer(200);
		assert.deepEqual(await Read.fetchGitHubApi('/a'), { status: 200 });
		assert.deepEqual(requests, [
			[
				'https://api.invalid/a',
				{
					headers: {
						Accept: 'application/vnd.github+json',
						Authorization: 'Bearer planted',
						'X-GitHub-Api-Version': '2022-11-28'
					}
				}
			]
		]);
		for (const status of [304, 499]) {
			global.fetch = answer(status);
			await assert.rejects(
				Read.fetchGitHubApi('/a'),
				new RegExp(`^Error: GitHub API /a answered ${status}$`)
			);
		}
		global.fetch = async () => {
			throw new TypeError('reset');
		};
		const down = await pausesOf(() =>
			assert.rejects(Read.fetchGitHubApi('/a'), /^Error: GitHub API \/a connection failed: reset$/)
		);
		assert.deepEqual(down.pauses, PAUSES);
		assert.deepEqual(
			down.said,
			PAUSES.map(
				(ms) => `GitHub server error, read repeated in ${ms / 1000} s: /a connection failed: reset`
			)
		);
		// The run of dev of 2026-12-30 lost its Apple verdict to an answer cut after its status.
		let cuts = 1;
		global.fetch = async () => ({
			ok: true,
			status: 200,
			json: async () => {
				if (cuts-- > 0) throw new TypeError('terminated');
				return { whole: true };
			}
		});
		const cut = await pausesOf(async () =>
			assert.deepEqual(await Read.fetchGitHubApi('/a'), { whole: true })
		);
		assert.deepEqual(cut.pauses, PAUSES.slice(0, 1));
		assert.deepEqual(cut.said, [
			`GitHub server error, read repeated in ${PAUSES[0] / 1000} s: /a answer cut short: terminated`
		]);
		cuts = Infinity;
		await pausesOf(() =>
			assert.rejects(
				Read.fetchGitHubApi('/a'),
				/^Error: GitHub API \/a answer cut short: terminated$/
			)
		);
		global.fetch = answer(500);
		const failing = await pausesOf(() =>
			assert.rejects(Read.fetchGitHubApi('/a'), /^Error: GitHub API \/a answered 500$/)
		);
		assert.deepEqual(failing.pauses, PAUSES);
	} finally {
		global.fetch = realFetch;
	}
}

/**
 * Plants a `gh` that answers /refused with a 404 and any other endpoint with a
 * JSON string of as many bytes as the endpoint's last part asks for.
 */
function plantGh(folder) {
	const source = `#!${process.execPath}
const [verb, endpoint] = process.argv.slice(2);
if (verb !== 'api' || endpoint === '/refused') {
	process.stderr.write('HTTP 404: ' + endpoint + '\\n');
	process.exit(1);
}
process.stdout.write('"' + 'x'.repeat(Number(endpoint.split('/').pop()) - 2) + '"');
`;
	fs.writeFileSync(path.join(folder, 'gh'), source, { mode: 0o755 });
}

function ghAnswersUpToFourMebibytes() {
	const most = 4 * 1024 * 1024;
	commands.length = 0;
	assert.equal(Read.readGitHubApi(`/a/${most}`).length, most - 2);
	assert.throws(() => Read.readGitHubApi(`/a/${most + 1}`), /ENOBUFS/);
	assert.equal(Read.readGitHubApi('/a/12', 12).length, 10);
	// A refusal carries gh's own words: the pauses above are decided on them.
	assert.throws(
		() => Read.readGitHubApi('/refused'),
		({ stderr }) => stderr === 'HTTP 404: /refused\n'
	);
	commands.length = 0;
	assert.deepEqual(Read.readGitHubApis([]), []);
	assert.deepEqual(Read.readGitHubApis(['/a/4']), ['xx']);
	assert.deepEqual(commands, [['gh', ['api', '/a/4']]], 'one read needs no second process');
	commands.length = 0;
	// Together over Node's own buffer: the whole batch still comes back.
	const two = Read.readGitHubApis([`/a/${most}`, '/a/4']);
	assert.deepEqual([two[0].length, two[1]], [most - 2, 'xx']);
	assert.deepEqual(commands, [[process.execPath, [SCRIPT, 'batch']]]);
	const batch = (endpoints) =>
		spawnSync(process.execPath, [SCRIPT, 'batch'], {
			input: JSON.stringify(endpoints),
			encoding: 'utf8',
			maxBuffer: 1 << 26
		});
	assert.equal(batch([`/a/${most}`]).status, 0);
	assert.equal(batch([`/a/${most + 1}`]).status, 1);
	const refused = batch(['/a/4', '/refused']);
	assert.equal(refused.status, 1);
	assert.equal(refused.stdout, '');
	assert.equal(refused.stderr, 'HTTP 404: /refused\n\n');
	// The second process writes what gh said to the job log as it comes.
	const caught = spawnSync(
		process.execPath,
		[
			'-e',
			`try { require(${JSON.stringify(SCRIPT)}).readGitHubApis(['/a/4', '/refused']); } catch {}`
		],
		{ encoding: 'utf8' }
	);
	assert.match(caught.stderr, /HTTP 404: \/refused/);
}

// A pause that never ends would otherwise leave the process without a verdict.
process.exitCode = 1;
(async () => {
	await ghReadsPauseAndSaySo();
	await fetchSendsTheTokenAndStops();
	// A POSIX script stands for gh; Windows starts no such file.
	if (process.platform !== 'win32') {
		const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'gh-limits-'));
		const inherited = process.env.PATH;
		try {
			plantGh(folder);
			process.env.PATH = folder + path.delimiter + inherited;
			ghAnswersUpToFourMebibytes();
		} finally {
			process.env.PATH = inherited;
			fs.rmSync(folder, { recursive: true, force: true });
		}
	}
	console.log('PASS GitHub reader: its pauses, its request and its size limit');
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
});
