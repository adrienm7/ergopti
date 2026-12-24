// tools/test/test-rerun-unstarted.cjs

/**
 * ==============================================================================
 * TEST MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * Holds the automatic re-run to what the maintainer allowed: three times each, spaced, only jobs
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
const { SITE_TEST_JOBS } = require('../ci/site-deploy-admission.cjs');
const { FOLLOWED, rerunUnstarted, followRun, followAll } = require('../ci/rerun-unstarted.cjs');

const PREFIX = '/repos/o/r';
const RUN = { id: 7, event: 'push', head_branch: 'dev', status: 'completed', html_url: 'u' };
const SHA = 'a'.repeat(40);
const NEVER = 'The job was not acquired by Runner of type hosted even after multiple attempts';
let ids = 0;
const job = (name, conclusion, steps = 1) => ({
	id: ++ids,
	name,
	conclusion,
	steps: Array.from({ length: steps }, () => ({})),
	completed_at: '2026-12-23T09:00:00Z'
});
// The site of the attempt that just ended was published before anything is asked.
const PUBLISHED = {
	workflow_runs: [{ id: 50, status: 'completed', created_at: '2027-01-01T00:00:00Z' }]
};
const unstarted = (name) => ({
	...job(name, 'cancelled', 0),
	why: NEVER,
	completed_at: '2026-12-23T10:00:00Z'
});
const verdict = (lane) => job(`${lane} / Verdict (All mandatory results)`, 'failure');

/** What GitHub answers for the annotations of one job. */
function annotationsOf(jobs, endpoint) {
	const { why } = jobs.find(({ id }) => endpoint.includes(`/${id}/`));
	return why ? [{ message: why }] : [];
}

/** Runs the tool on a synthetic run; returns its calls and its summary. */
async function judge({ run = {}, newer = [], jobs, workflow = 'ci.yml', newestPush = SHA }) {
	const posts = [];
	let text = '';
	const read = (endpoint) => {
		const path = endpoint.slice(PREFIX.length);
		if (path === `/actions/runs/${RUN.id}`)
			return { ...RUN, conclusion: 'failure', run_attempt: 1, ...run };
		if (path.startsWith(`/actions/workflows/${workflow}/runs?`))
			return { workflow_runs: [...newer, RUN] };
		if (path.startsWith('/actions/workflows/ci.yml/runs?'))
			return { workflow_runs: [{ id: 99, head_sha: newestPush }] };
		if (path.startsWith('/actions/workflows/deploy-site.yml/runs?')) return PUBLISHED;
		const page = /\/jobs\?filter=latest&per_page=\d+&page=(\d+)$/.exec(path);
		if (page) return { jobs: jobs.slice((page[1] - 1) * API_PAGE_SIZE, page[1] * API_PAGE_SIZE) };
		const annotated = /^\/check-runs\/(\d+)\/annotations$/.exec(path);
		assert.ok(annotated, `unexpected read ${endpoint}`);
		return annotationsOf(jobs, path);
	};
	const kind = await rerunUnstarted(
		{ repository: 'o/r', runId: String(RUN.id), workflow, sha: SHA },
		{
			read,
			post: (endpoint) => posts.push(endpoint),
			summary: (line) => (text += line),
			pause: async () => {}
		}
	);
	return { kind, posts, text };
}

const green = job('Common / Unit tests (Menus)', 'success');
const [macA, macB] = ['Tooltip canvas', 'Managed Ollama'].map((lot) =>
	unstarted(`macOS / E2E tests (${lot})`)
);
const real = job('Windows / Unit tests (core)', 'failure', 9);

async function decisions() {
	// Nothing failed on its own: GitHub's « failed jobs » are exactly the missing ones.
	const both = await judge({ jobs: [green, macA, macB, verdict('macOS')] });
	assert.deepEqual(both.posts, [`${PREFIX}/actions/runs/7/rerun-failed-jobs`]);
	for (const { name } of [macA, macB])
		assert.ok(both.text.includes(`- ${name}`), `${name} is named`);

	// The other followed workflows exist, and the newest push alone follows them, by
	// the attempts GitHub counts: an earlier wait has read the refusals before.
	for (const workflow of FOLLOWED.slice(1)) {
		const { kind } = await judge({ workflow, jobs: [macA] });
		assert.equal(kind, 'failed-jobs', workflow);
		for (const none of [{ newestPush: 'b'.repeat(40) }, { run: { run_attempt: 4 } }])
			assert.equal((await judge({ workflow, jobs: [macA], ...none })).kind, 'none', workflow);
		const { on } = YAML.parse(fs.readFileSync(abs('github.workflows', workflow), 'utf8'));
		assert.ok(on.push.branches.includes('dev'), `${workflow} runs on a push of dev`);
	}

	// The missing job may sit on any page.
	const filler = Array.from({ length: API_PAGE_SIZE + 3 }, (_, at) =>
		job(`Linux / ${at}`, 'success')
	);
	assert.equal((await judge({ jobs: [...filler, macA] })).kind, 'failed-jobs');

	// A real red in another lane is never run again: only the single missing job is.
	const beside = await judge({ jobs: [macA, real, verdict('macOS'), verdict('Windows')] });
	assert.deepEqual(beside.posts, [`${PREFIX}/actions/jobs/${macA.id}/rerun`]);

	// Two missing in one lane beside a real red elsewhere: one now, the other named as next.
	const first = await judge({ jobs: [macA, macB, real] });
	assert.deepEqual(first.posts, [`${PREFIX}/actions/jobs/${macA.id}/rerun`]);
	assert.match(first.text, /their turn comes next:[^]*Managed Ollama/);

	// A lane that is red anyway: left, and named.
	const left = await judge({
		jobs: [macA, job('macOS / E2E tests (Native XCTest)', 'failure', 4)]
	});
	assert.deepEqual(left.posts, []);
	assert.match(left.text, /ran and failed[^]*Never started and not run again:[^]*Tooltip canvas/);
}

async function greenWithoutThem() {
	// A run is green without its Apple silicon cells: they are still asked for, one by one.
	const shown = job('macOS / Verdict (Not proven on Apple silicon)', 'failure');
	const jobs = [green, macA, macB, verdict('macOS'), shown];
	const run = { conclusion: 'success' };
	const asked = await judge({ run, jobs });
	assert.deepEqual(asked.posts, [`${PREFIX}/actions/jobs/${macA.id}/rerun`]);
	assert.match(asked.text, /their turn comes next:[^]*Managed Ollama/);
	assert.equal((await judge({ run, jobs: [green] })).kind, 'none');
}

async function moreDecisions() {
	// The cell that receives a build no Mac made is red for that alone: it goes with it.
	const build = unstarted('macOS / E2E tests (Managed Ollama build (macOS 15, Apple silicon))');
	const receiving = job(
		'macOS / E2E tests (Managed Ollama (macOS 15, Apple silicon))',
		'failure',
		9
	);
	const chain = await judge({ jobs: [green, build, receiving, verdict('macOS')] });
	assert.deepEqual(chain.posts, [`${PREFIX}/actions/runs/7/rerun-failed-jobs`]);
	assert.ok(chain.text.includes(`- ${receiving.name}`), 'the receiving cell is named');
	// It counts as a red of its own when its build did run, or when the other one is missing.
	const intel = unstarted('macOS / E2E tests (Managed Ollama build (macOS 15, Intel))');
	for (const jobs of [
		[job(build.name, 'success'), receiving, macA],
		[intel, receiving]
	])
		assert.deepEqual(
			(await judge({ jobs })).posts,
			[],
			'a real red beside a missing machine is left'
		);

	// Whatever is not exactly that runs nothing again.
	for (const [why, options] of [
		['a run a newer one has tested', { newer: [{ id: 8, conclusion: 'failure' }], jobs: [macA] }],
		['another branch', { run: { head_branch: 'main' }, jobs: [macA] }],
		['a manual run', { run: { event: 'workflow_dispatch' }, jobs: [macA] }],
		['a cancelled run', { run: { conclusion: 'cancelled' }, jobs: [macA] }],
		['a run still going', { run: { status: 'in_progress' }, jobs: [macA] }],
		['a job cancelled for another reason', { jobs: [job('macOS / x', 'cancelled', 0)] }],
		['a job stopped while it ran', { jobs: [{ ...job('macOS / x', 'cancelled', 3), why: NEVER }] }],
		['a real red alone', { jobs: [real] }]
	])
		assert.deepEqual((await judge(options)).posts, [], `${why} is not run again`);

	// A newer push that has not finished ends nothing: that is what left every Mac job missing.
	for (const conclusion of [null, 'cancelled'])
		assert.equal(
			(await judge({ newer: [{ id: 8, conclusion }], jobs: [macA] })).kind,
			'failed-jobs'
		);

	for (const [repository, runId] of [
		['o/r; rm', '7'],
		['o/r', '7/../8'],
		['o/r', undefined]
	])
		await assert.rejects(rerunUnstarted({ repository, runId }, {}), /Invalid/);
}

/**
 * Follows a push whose run gives, attempt after attempt, the jobs listed.
 * @param {object[][]} attempts Jobs of each attempt.
 * @param {object} [options] finished names a later push that ends during that attempt,
 *   queued how many polls one waits for a place.
 * @returns {Promise<{count: number, posts: string[], waits: number[]}>} The
 *   re-runs, and the pauses made before each and before the end.
 */
async function follow(
	attempts,
	{ finished = 0, queued = 0, stuck = false, first = 1, workflow, deploys = () => null } = {}
) {
	const posts = [];
	const waits = [];
	const told = [];
	let attempt = first;
	let pauses = 0;
	// A job tried again ends later; one that is a copy keeps its end.
	const jobs = () =>
		attempts[attempt - 1].map((one) =>
			one.why ? { ...one, completed_at: `2026-12-23T1${attempt}:00:00Z` } : one
		);
	const run = () => ({
		...RUN,
		status: stuck ? 'in_progress' : 'completed',
		run_attempt: attempt,
		conclusion: jobs().every((one) => one.conclusion === 'success') ? 'success' : 'failure'
	});
	const count = await followRun(
		{ repository: 'o/r', sha: SHA, workflow },
		{
			read: (endpoint) => {
				if (endpoint.includes('/ci.yml/runs?') && endpoint.includes('head_sha='))
					return { workflow_runs: attempts.length ? [run()] : [] };
				// Only CI starts on every push: another's newest run may be an older push's.
				if (workflow && endpoint.includes(`/${workflow}/runs?`)) return { workflow_runs: [run()] };
				if (workflow && endpoint.includes('/ci.yml/runs?'))
					return { workflow_runs: [{ id: 99, head_sha: SHA }] };
				if (endpoint.includes('/ci.yml/runs?'))
					return {
						workflow_runs: [
							{ id: 8, status: pauses < queued ? 'pending' : 'in_progress', conclusion: null },
							...(attempt === finished ? [{ id: 9, conclusion: 'success' }] : []),
							RUN
						]
					};
				if (endpoint.includes('/deploy-site.yml/runs?'))
					return deploys(pauses, attempt) ?? PUBLISHED;
				if (endpoint.includes('/jobs?')) return { jobs: jobs() };
				if (endpoint.includes('/annotations')) return annotationsOf(jobs(), endpoint);
				return run();
			},
			post: (endpoint) => {
				posts.push(endpoint);
				if (endpoint.endsWith('/dispatches')) return;
				waits.push(pauses);
				attempt += 1;
			},
			summary: (text) => told.push(text),
			sleep: async () => void (pauses += 1)
		}
	);
	return { count, posts, waits: [...waits, pauses], text: told.join('') };
}

/** Replays what GitHub really listed. */
async function recorded() {
	const { runs } = JSON.parse(
		fs.readFileSync(abs('tools.test', 'fixtures', 'rerun-unstarted-runs.json'), 'utf8')
	);
	const listed = (jobs) =>
		jobs.map(({ steps, annotation, ...one }) => ({
			...one,
			steps: Array.from({ length: steps }, () => ({})),
			why: annotation
		}));
	const named = (jobs, name) => jobs.find((one) => one.name.includes(name));

	// Three Macs missing beside a site check that really failed: the build the others
	// receive goes first, by its own id, and the site check never does.
	const [three] = runs['51348244415'];
	const now = await judge({ jobs: listed(three).reverse() });
	assert.deepEqual(now.posts, [
		`${PREFIX}/actions/jobs/${named(three, 'Managed Ollama build').id}/rerun`
	]);
	assert.doesNotMatch(now.text, /Stable site/);

	// One Mac missing beside real reds; served by the re-run, nothing more is asked.
	const [before, after] = runs['51260074634'];
	const missing = named(before, 'Launcher XCTest');
	const asked = await judge({ jobs: listed(before) });
	assert.deepEqual(asked.posts, [`${PREFIX}/actions/jobs/${missing.id}/rerun`]);
	assert.equal((await judge({ jobs: listed(after) })).kind, 'none');
	// What GitHub does with the others: new ids, the end time they had.
	const copied = after.filter((one) => before.some((o) => o.completed_at === one.completed_at));
	assert.ok(copied.length > 5, `${copied.length} copies`);
	assert.ok(copied.every((one) => before.every((o) => o.id !== one.id)));
}

/** The workflows that not every push starts. */
async function otherWorkflows() {
	// Another workflow's newest run may already be at its third attempt: one re-run is left.
	const left = await follow(
		Array.from({ length: 4 }, () => [macA]),
		{ workflow: FOLLOWED[1], first: 3 }
	);
	assert.deepEqual([left.count, left.waits], [1, [15, 15]]);
	// One that cannot be read is an error, once the others were followed.
	const asked = new Set();
	await assert.rejects(
		followAll(
			{ repository: 'o/r', sha: SHA },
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
}

/** A re-run puts the run back to queued, and Deploy site publishes an ended one alone. */
async function publication() {
	const attempts = [[macA], [green]];
	const created = '2026-12-23T11:00:05Z';
	const listing = (...runs) => ({ workflow_runs: runs });
	const going = { id: 51, status: 'in_progress', created_at: created };
	const ended = { ...going, status: 'completed' };
	const earlier = { ...ended, id: 49, created_at: '2026-12-23T08:00:00Z' };
	// It is still publishing, or GitHub has not created it yet: nothing is asked before its end.
	const slow = await follow(attempts, {
		deploys: (polls) => {
			if (polls === 0) return listing(earlier);
			return listing(polls < 5 ? going : ended, earlier);
		}
	});
	assert.deepEqual([slow.count, slow.waits], [1, [5, 5]]);
	// None comes: an earlier attempt's never counts for this one.
	const none = await follow(attempts, { deploys: () => listing(earlier) });
	assert.deepEqual([none.count, none.waits], [1, [2, 2]]);
	// One that never ends holds nothing for good, and the summary says so.
	const stuck = await follow(attempts, { deploys: () => listing(going) });
	assert.equal(stuck.count, 1);
	assert.equal(stuck.waits[0], 30);
	assert.match(stuck.text, /deploy-site\.yml has not ended/);
	// The tested site is sent before the first re-run, and only once: the later
	// attempt lists its jobs as copies.
	const site = [...SITE_TEST_JOBS, 'Common / Build (Dev site)'].map((name) => job(name, 'success'));
	const both = await follow(attempts.map((jobs) => [...site, ...jobs]));
	assert.deepEqual(
		both.posts.map((endpoint) => endpoint.split('/').at(-1)),
		['dispatches', 'rerun-failed-jobs']
	);
}

async function waits() {
	// Refused every time: three re-runs, the second and third half an hour later.
	const refused = await follow(Array.from({ length: 4 }, () => [green, macA]));
	assert.equal(refused.count, 3);
	assert.deepEqual(refused.waits, [0, 15, 30, 30]);
	assert.deepEqual(new Set(refused.posts).size, 1, 'always the failed jobs of that run');
	// Served at the second try: nothing more is asked.
	assert.equal((await follow([[macA], [green]])).count, 1);
	// Beside a real red, the missing jobs take turns; a copy has a new id and no annotation.
	const copy = (one) => ({
		...one,
		id: ++ids,
		why: undefined,
		completed_at: '2026-12-23T11:00:00Z'
	});
	const served = job(macA.name, 'success');
	const turns = await follow([
		[macA, macB, real],
		[served, copy(macB), real],
		[served, job(macB.name, 'success'), real]
	]);
	assert.equal(turns.count, 2);
	assert.match(turns.posts[0], new RegExp(`/jobs/${macA.id}/rerun$`));
	assert.deepEqual(turns.waits, [0, 0, 0], 'another job needs no spacing');
	// Three tries, then it is left, beside a real red too.
	assert.equal((await follow(Array.from({ length: 5 }, () => [macA, real]))).count, 3);
	// A newer run that finishes takes the jobs over.
	assert.equal((await follow([[macA], [macA], [macA]], { finished: 2 })).count, 1);
	// A push that waits for its place keeps it: the re-run is asked once it has started.
	assert.deepEqual((await follow([[macA], [green]], { queued: 4 })).waits, [4, 4]);
	assert.equal((await follow([])).count, 0, 'a push without a CI run ends the wait');
	await assert.rejects(follow([[macA]], { stuck: true }), /did not end in time/);
	await assert.rejects(followRun({ repository: 'o/r', sha: 'dev' }, {}), /Invalid source/);
	console.log('[OK] only jobs GitHub never started run again, three times at most, each named.');
}
decisions()
	.then(greenWithoutThem)
	.then(moreDecisions)
	.then(recorded)
	.then(otherWorkflows)
	.then(publication)
	.then(waits)
	.catch((error) => {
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
assert.equal(workflow.concurrency, undefined, 'a newer push never ends the wait of another');
const ci = YAML.parse(fs.readFileSync(abs('github.workflows', 'ci.yml'), 'utf8'));
assert.match(
	ci.concurrency.group,
	/github\.ref == 'refs\/heads\/dev' && github\.run_attempt > 1 && format\('rerun-\{0\}', github\.run_id\)/,
	'a re-run on dev holds no newer push'
);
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
