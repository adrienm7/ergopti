// tools/test/mutation/tools/maintainer-scaffolds/competitor-links.test.cjs

/**
 * ==============================================================================
 * MODULE: Competitor Link Checker Mutation Suite
 * DESCRIPTION:
 * With a faked registry and network: which links are asked for and how, what
 * a dead one prints and the failing status it ends with.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');

const repoPaths = require('../../../../lib/repo-paths.cjs');
const { fakeProcess, load, until } = require('../lib/load.cjs');

const H = 'https://';
const registry = (files) => ({
	COMPETITORS_FILE: 'competitors.json',
	loadCompetitors: () => files
});
const one = (...sources) => [
	{
		dir: 'm',
		file: { competitors: [{ features: sources.map((source) => ({ source })) }] }
	}
];

/**
 * Runs the checker once and waits for it to end.
 * @param {{files?: object[], answer?: Function, argv?: string[]}} [world] `answer`
 *   gives a status, or throws, for (url, method).
 * @returns {Promise<object>} Requests, timeouts, output and exit codes.
 */
async function check({ files = one(`${H}a`), answer = () => 200, argv = [] } = {}) {
	const requests = [];
	const exits = [];
	const timeouts = [];
	let flying = 0;
	let peak = 0;
	const proc = fakeProcess({ argv: ['node', 'check', ...argv] });
	proc.exit = (code) => exits.push(code);
	const loaded = load('maintainer/check-competitor-links.cjs', {
		process: proc,
		stubs: { '../lib/site/competitors/competitors.cjs': registry(files) },
		globals: {
			AbortSignal: {
				timeout: (ms) => {
					timeouts.push(ms);
					return `signal ${ms}`;
				}
			},
			fetch: async (url, options) => {
				requests.push({ url, ...options });
				peak = Math.max(peak, ++flying);
				await new Promise((resolve) => setImmediate(resolve));
				flying--;
				const status = answer(url, options.method);
				return { status, ok: status >= 200 && status < 300 };
			}
		}
	});
	const done = () => exits.length || loaded.logs.length;
	await until(done);
	const text = (rows) => rows.map((row) => row.join(' '));
	return {
		requests,
		timeouts,
		exits,
		peak,
		logs: text(loaded.logs),
		errors: text(loaded.errors)
	};
}

const throwing = (name, message) => () => {
	throw Object.assign(new Error(message), { name });
};

test('every link of a file is asked once, with a redirect followed and a timeout', async () => {
	const files = [
		{
			dir: 'one',
			file: {
				ergopti: [{ source: `${H}ours` }, { source: `${repoPaths.rel('docs')}/local.md` }],
				competitors: [
					{
						product: {
							url: `${H}url`,
							source: `${H}src`,
							references: [{ url: `${H}ref` }]
						},
						features: [{ source: `${H}feature` }, { source: `${H}url` }]
					},
					{ product: { url: `${H}url2`, source: `${H}url2` }, features: [] }
				]
			}
		},
		{ dir: 'two', file: { competitors: [{ features: [{ source: `${H}feature` }] }] } }
	];
	const run = await check({ files });
	assert.deepEqual(
		run.requests.map((r) => r.url),
		['ours', 'url', 'src', 'ref', 'feature', 'url2'].map((name) => H + name)
	);
	assert.deepEqual(run.requests[0], {
		url: `${H}ours`,
		method: 'HEAD',
		redirect: 'follow',
		signal: 'signal 20000'
	});
	assert.deepEqual(run.logs, ['6 of 6 competitor links answer']);
	assert.deepEqual([run.errors, run.exits], [[], []]);
});

test('dead links are listed in order with every file citing them, and fail the run', async () => {
	const files = [
		...one(`${H}c`, `${H}a`, `${H}b`, `${H}d`),
		{ dir: 'n', file: { competitors: [{ features: [{ source: `${H}c` }] }] } }
	];
	const run = await check({ files, answer: (url) => (url === `${H}b` ? 200 : 404) });
	assert.deepEqual(run.errors, [
		`HTTP 404  ${H}a\n    cited by m/competitors.json`,
		`HTTP 404  ${H}c\n    cited by m/competitors.json, n/competitors.json`,
		`HTTP 404  ${H}d\n    cited by m/competitors.json`
	]);
	assert.deepEqual(run.logs, ['1 of 4 competitor links answer']);
	assert.deepEqual(run.exits, [1]);
});

test('a server refusing HEAD is asked again with GET', async () => {
	for (const status of [403, 405, 501]) {
		const run = await check({ answer: (_, method) => (method === 'HEAD' ? status : 200) });
		assert.deepEqual(
			run.requests.map((r) => r.method),
			['HEAD', 'GET']
		);
		assert.deepEqual([run.errors, run.exits], [[], []]);
		const still = await check({ answer: () => status });
		assert.equal(still.requests.length, 2);
		assert.match(still.errors[0], new RegExp(`^HTTP ${status} `));
		assert.deepEqual(still.exits, [1]);
	}
	const gone = await check({ answer: () => 410 });
	assert.equal(gone.requests.length, 1);
	assert.match(gone.errors[0], /^HTTP 410 /);
});

test('a request that fails is retried with GET, then reported by its cause', async () => {
	const recovered = await check({
		answer: (_, method) => (method === 'HEAD' ? throwing('TypeError', 'reset')() : 200)
	});
	assert.deepEqual([recovered.requests.length, recovered.exits], [2, []]);
	const dead = await check({ answer: throwing('TypeError', 'no such host') });
	assert.equal(dead.requests.length, 2);
	assert.match(dead.errors[0], /^no such host {2}https:\/\/a\n/);
	assert.deepEqual(dead.exits, [1]);
	const slow = await check({ answer: throwing('TimeoutError', 'aborted') });
	assert.match(slow.errors[0], /^timed out {2}/);
});

test('six requests run at once', async () => {
	const run = await check({ files: one(...'abcdefghij'.split('').map((c) => H + c)) });
	assert.equal(run.peak, 6);
	assert.deepEqual(run.logs, ['10 of 10 competitor links answer']);
});

test('the timeout is given in seconds and must be a positive number', async () => {
	const run = await check({ argv: ['--timeout=2.5'] });
	assert.deepEqual(run.timeouts, [2500]);
	assert.deepEqual((await check({ argv: ['--timeout=0.5'] })).timeouts, [500]);
	for (const flag of ['--timeout=0', '--timeout=-1', '--timeout=soon', '--timeout=Infinity']) {
		const bad = await check({ argv: [flag] });
		assert.deepEqual(bad.errors, [
			`--timeout must be a positive number of seconds, got « ${flag} »`
		]);
		assert.deepEqual([bad.requests, bad.logs, bad.exits], [[], [], [1]]);
	}
});
