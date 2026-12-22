// tools/test/test-rerun-unstarted.cjs

/**
 * ==============================================================================
 * TEST MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * Holds the automatic re-run to what the maintainer allowed: once, only jobs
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
const { rerunUnstarted } = require('../ci/rerun-unstarted.cjs');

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
function judge({ run = {}, newest = RUN.id, jobs }) {
	const posts = [];
	let text = '';
	const read = (endpoint) => {
		const path = endpoint.slice(PREFIX.length);
		if (path === `/actions/runs/${RUN.id}`)
			return { ...RUN, conclusion: 'failure', run_attempt: 1, ...run };
		if (path.startsWith('/actions/workflows/ci.yml/runs?'))
			return { workflow_runs: [{ id: newest }] };
		const page = /\/jobs\?filter=latest&per_page=\d+&page=(\d+)$/.exec(path);
		if (page) return { jobs: jobs.slice((page[1] - 1) * API_PAGE_SIZE, page[1] * API_PAGE_SIZE) };
		const annotated = /^\/check-runs\/(\d+)\/annotations$/.exec(path);
		assert.ok(annotated, `unexpected read ${endpoint}`);
		const why = jobs.find(({ id }) => id === Number(annotated[1])).why;
		return why ? [{ message: why }] : [];
	};
	const kind = rerunUnstarted(
		{ repository: 'o/r', runId: String(RUN.id) },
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

// Whatever is not exactly that runs nothing again.
for (const [why, options] of [
	['a second attempt', { run: { run_attempt: 2 }, jobs: [macA] }],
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

// The workflow: after a red push run of dev, with the least a re-run needs.
const file = rel('github.workflows', 'rerun-unstarted.yml');
const workflow = YAML.parse(
	fs.readFileSync(abs('github.workflows', 'rerun-unstarted.yml'), 'utf8')
);
assert.deepEqual(workflow.on, {
	workflow_run: { workflows: ['CI'], types: ['completed'], branches: ['dev'] }
});
assert.deepEqual(workflow.permissions, { contents: 'read' }, file);
assert.deepEqual(Object.keys(workflow.jobs), ['rerun']);
const { rerun } = workflow.jobs;
assert.deepEqual(rerun.permissions, { contents: 'read', actions: 'write', checks: 'read' });
assert.match(rerun.if, /run_attempt == 1/);
const [checkout] = rerun.steps;
assert.deepEqual(
	checkout.with,
	{ 'persist-credentials': false },
	'only trusted code is checked out'
);
assert.deepEqual(
	rerun.steps.filter((step) => step.env).map((step) => step.run),
	[`node ${rel('tools.ci', 'rerun-unstarted.cjs')}`],
	'one step alone holds the token'
);
console.log('[OK] only jobs GitHub never started run again, once, and each is named.');
