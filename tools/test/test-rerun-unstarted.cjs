// tools/test/test-rerun-unstarted.cjs

/**
 * ==============================================================================
 * TEST MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * Holds the automatic re-run to what the maintainer allowed: three times, spaced, only jobs
 * no runner took, never one that ran and failed, every one of them named, and
 * a token that can do nothing else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const YAML = require('yaml');
const { rel, abs } = require('../lib/repo-paths.cjs');
const { API_PAGE_SIZE } = require('../ci/github-api-page.cjs');
const { FOLLOWED, rerunUnstarted, followRun, followAll } = require('../ci/rerun-unstarted.cjs');

const PREFIX = '/repos/o/r';
const RUN = { id: 7, event: 'push', head_branch: 'dev', status: 'completed', html_url: 'u' };
const NEVER = 'The job was not acquired by Runner of type hosted even after multiple attempts';
let ids = 0;
const job = (name, conclusion, steps = 1) => ({
	id: ++ids,
	name,
	conclusion,
	steps: Array.from({ length: steps }, () => ({}))
});
const unstarted = (name) => ({ ...job(name, 'cancelled', 0), why: NEVER });
const verdict = (lane) => job(`${lane} / Verdict (All mandatory results)`, 'failure');

/** Runs the tool on a synthetic run; returns its calls and its summary. */
function judge({ run = {}, newest = RUN.id, jobs, workflow = 'ci.yml' }) {
	const posts = [];
	let text = '';
	const read = (endpoint) => {
		const path = endpoint.slice(PREFIX.length);
		if (path === `/actions/runs/${RUN.id}`)
			return { ...RUN, conclusion: 'failure', run_attempt: 1, ...run };
		if (path.startsWith(`/actions/workflows/${workflow}/runs?`))
			return { workflow_runs: [{ id: newest }] };
		const page = /\/jobs\?filter=latest&per_page=\d+&page=(\d+)$/.exec(path);
		if (page) return { jobs: jobs.slice((page[1] - 1) * API_PAGE_SIZE, page[1] * API_PAGE_SIZE) };
		const annotated = /^\/check-runs\/(\d+)\/annotations$/.exec(path);
		assert.ok(annotated, `unexpected read ${endpoint}`);
		const why = jobs.find(({ id }) => id === Number(annotated[1])).why;
		return why ? [{ message: why }] : [];
	};
	const kind = rerunUnstarted(
		{ repository: 'o/r', runId: String(RUN.id), workflow },
		{ read, post: (endpoint) => posts.push(endpoint), summary: (line) => (text += line) }
	);
	return { kind, posts, text };
}

const green = job('Common / Unit tests (Menus)', 'success');
const [macA, macB] = ['Tooltip canvas', 'Managed Ollama'].map((lot) =>
	unstarted(`macOS / E2E tests (${lot})`)
);
const real = job('Windows / Unit tests (core)', 'failure', 9);

// Nothing failed on its own: GitHub's « failed jobs » are exactly the missing ones.
const both = judge({ jobs: [green, macA, macB, verdict('macOS')] });
assert.deepEqual(both.posts, [`${PREFIX}/actions/runs/7/rerun-failed-jobs`]);
for (const { name } of [macA, macB]) assert.ok(both.text.includes(`- ${name}`), `${name} is named`);

// The other followed workflows are judged against their own newest run, and exist.
for (const workflow of FOLLOWED) {
	assert.equal(judge({ workflow, jobs: [macA] }).kind, 'failed-jobs', workflow);
	assert.equal(judge({ workflow, newest: 8, jobs: [macA] }).kind, 'none', workflow);
	const { on } = YAML.parse(fs.readFileSync(abs('github.workflows', workflow), 'utf8'));
	assert.ok(on.push.branches.includes('dev'), `${workflow} runs on a push of dev`);
}

// The missing job may sit on any page.
const filler = Array.from({ length: API_PAGE_SIZE + 3 }, (_, at) =>
	job(`Linux / ${at}`, 'success')
);
assert.equal(judge({ jobs: [...filler, macA] }).kind, 'failed-jobs');

// A real red in another lane is never run again: only the single missing job is.
const beside = judge({ jobs: [macA, real, verdict('macOS'), verdict('Windows')] });
assert.deepEqual(beside.posts, [`${PREFIX}/actions/jobs/${macA.id}/rerun`]);

// Two missing in one lane beside a real red, or one whose lane is red anyway: left, and named.
for (const jobs of [
	[macA, macB, real],
	[macA, job('macOS / E2E tests (Native XCTest)', 'failure', 4)]
]) {
	const left = judge({ jobs });
	assert.deepEqual(left.posts, []);
	assert.match(left.text, /ran and failed[^]*Never started and not run again:[^]*Tooltip canvas/);
}

// The cell that receives a build no Mac made is red for that alone: it goes with it.
const build = unstarted('macOS / E2E tests (Managed Ollama build (macOS 15, Apple silicon))');
const receiving = job('macOS / E2E tests (Managed Ollama (macOS 15, Apple silicon))', 'failure', 9);
const chain = judge({ jobs: [green, build, receiving, verdict('macOS')] });
assert.deepEqual(chain.posts, [`${PREFIX}/actions/runs/7/rerun-failed-jobs`]);
assert.ok(chain.text.includes(`- ${receiving.name}`), 'the receiving cell is named');
// It counts as a red of its own when its build did run, or when the other one is missing.
const intel = unstarted('macOS / E2E tests (Managed Ollama build (macOS 15, Intel))');
for (const jobs of [
	[job(build.name, 'success'), receiving, macA],
	[intel, receiving]
])
	assert.deepEqual(judge({ jobs }).posts, [], 'a real red beside a missing machine is left');

// Whatever is not exactly that runs nothing again.
for (const [why, options] of [
	['a fourth attempt', { run: { run_attempt: 4 }, jobs: [macA] }],
	['a newer push', { newest: 8, jobs: [macA] }],
	['another branch', { run: { head_branch: 'main' }, jobs: [macA] }],
	['a manual run', { run: { event: 'workflow_dispatch' }, jobs: [macA] }],
	['a cancelled run', { run: { conclusion: 'cancelled' }, jobs: [macA] }],
	['a run still going', { run: { status: 'in_progress' }, jobs: [macA] }],
	['a job cancelled for another reason', { jobs: [job('macOS / x', 'cancelled', 0)] }],
	['a job stopped while it ran', { jobs: [{ ...job('macOS / x', 'cancelled', 3), why: NEVER }] }],
	['a real red alone', { jobs: [real] }]
])
	assert.deepEqual(judge(options).posts, [], `${why} is not run again`);

for (const [repository, runId] of [
	['o/r; rm', '7'],
	['o/r', '7/../8'],
	['o/r', undefined]
])
	assert.throws(() => rerunUnstarted({ repository, runId }, {}), /Invalid/);

/**
 * Follows a push whose run gives, attempt after attempt, the jobs listed.
 * @param {object[][]} attempts Jobs of each attempt.
 * @param {object} [options] newest names a later push from that attempt on.
 * @returns {Promise<{count: number, posts: string[], waits: number[]}>} The
 *   re-runs, and the pauses made before each and before the end.
 */
async function follow(attempts, { newest = [], stuck = false, first = 1, workflow } = {}) {
	const posts = [];
	const waits = [];
	let attempt = first;
	let pauses = 0;
	const jobs = () => attempts[attempt - 1];
	const run = () => ({
		...RUN,
		status: stuck ? 'in_progress' : 'completed',
		run_attempt: attempt,
		conclusion: jobs().every((one) => one.conclusion === 'success') ? 'success' : 'failure'
	});
	const count = await followRun(
		{ repository: 'o/r', sha: 'a'.repeat(40), workflow },
		{
			read: (endpoint) => {
				if (endpoint.includes('/ci.yml/runs?') && endpoint.includes('head_sha='))
					return { workflow_runs: attempts.length ? [run()] : [] };
				// Only CI starts on every push: another's newest run may be an older push's.
				if (workflow && endpoint.includes(`/${workflow}/runs?`)) return { workflow_runs: [run()] };
				if (endpoint.includes('/ci.yml/runs?'))
					return { workflow_runs: [{ id: newest.includes(attempt) ? 8 : RUN.id }] };
				if (endpoint.includes('/jobs?')) return { jobs: jobs() };
				if (endpoint.includes('/annotations')) return [{ message: NEVER }];
				return run();
			},
			post: (endpoint) => {
				posts.push(endpoint);
				waits.push(pauses);
				attempt += 1;
			},
			summary: () => {},
			sleep: async () => void (pauses += 1)
		}
	);
	return { count, posts, waits: [...waits, pauses] };
}

async function waits() {
	// Refused every time: three re-runs, the second and third half an hour later.
	const refused = await follow(Array.from({ length: 4 }, () => [green, macA]));
	assert.equal(refused.count, 3);
	assert.deepEqual(refused.waits, [0, 15, 30, 30]);
	assert.deepEqual(new Set(refused.posts).size, 1, 'always the failed jobs of that run');
	// Served at the second try, or failing for real: nothing more is asked.
	assert.equal((await follow([[macA], [green]])).count, 1);
	assert.equal((await follow([[macA], [real, macA, macB]])).count, 1);
	// A newer push during the wait takes the jobs over.
	assert.equal((await follow([[macA], [macA], [macA]], { newest: [2] })).count, 1);
	// Another workflow's newest run may already be at its third attempt: one re-run is left.
	const left = await follow(
		Array.from({ length: 4 }, () => [macA]),
		{ workflow: 'remap-runtime-build.yml', first: 3 }
	);
	assert.deepEqual([left.count, left.waits], [1, [15, 15]]);
	// One that cannot be read is an error, once the others were followed.
	const asked = new Set();
	await assert.rejects(
		followAll(
			{ repository: 'o/r', sha: 'a'.repeat(40) },
			{
				read: (endpoint) => {
					const [, name] = /workflows\/([^/]+)\/runs/.exec(endpoint);
					asked.add(name);
					if (name === 'ci.yml') throw new Error('unreadable');
					return { workflow_runs: [] };
				},
				summary: () => {},
				sleep: async () => {}
			}
		),
		/A followed workflow failed/
	);
	assert.deepEqual([...asked], FOLLOWED);
	assert.equal((await follow([])).count, 0, 'a push without a CI run ends the wait');
	await assert.rejects(follow([[macA]], { stuck: true }), /did not end in time/);
	await assert.rejects(followRun({ repository: 'o/r', sha: 'dev' }, {}), /Invalid source/);
	console.log('[OK] only jobs GitHub never started run again, three times at most, each named.');
}
waits().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});

// The workflow: beside each push of dev, with the least a re-run needs.
const file = rel('github.workflows', 'rerun-unstarted.yml');
const workflow = YAML.parse(
	fs.readFileSync(abs('github.workflows', 'rerun-unstarted.yml'), 'utf8')
);
assert.deepEqual(workflow.on, {
	push: { branches: ['dev'] }
});
assert.equal(workflow.concurrency['cancel-in-progress'], true, 'a newer push replaces the wait');
assert.deepEqual(workflow.permissions, { contents: 'read' }, file);
assert.deepEqual(Object.keys(workflow.jobs), ['rerun']);
const { rerun } = workflow.jobs;
assert.deepEqual(rerun.permissions, { contents: 'read', actions: 'write', checks: 'read' });
const [checkout] = rerun.steps;
assert.deepEqual(checkout.with, { 'persist-credentials': false }, 'the checkout keeps no token');
assert.deepEqual(
	rerun.steps.filter((step) => step.env).map((step) => step.run),
	[`node ${rel('tools.ci', 'rerun-unstarted.cjs')}`],
	'one step alone holds the token'
);
