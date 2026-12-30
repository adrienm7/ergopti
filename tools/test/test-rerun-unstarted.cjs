// tools/test/test-rerun-unstarted.cjs

/**
 * ==============================================================================
 * TEST MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * Holds the automatic re-run to what the maintainer allowed: three times each, spaced, only jobs
 * no runner took or that never received the code, never one that ran and failed, every one of them named, and
 * a token that can do nothing else.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const YAML = require('yaml');
const { rel, abs } = require('../lib/repo-paths.cjs');
const { API_PAGE_SIZE } = require('../ci/runner/github-api-page.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');
const {
	FOLLOWED,
	rerunUnstarted,
	followRun,
	followAll
} = require('../ci/verdicts/rerun-unstarted.cjs');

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

	// The other followed workflows exist, and they are left once a newer push
	// changed the branch; the attempts GitHub counts are the tries of an earlier wait.
	for (const workflow of FOLLOWED.slice(1)) {
		const { kind } = await judge({ workflow, jobs: [macA] });
		assert.equal(kind, 'failed-jobs', workflow);
		for (const none of [
			{ newestPush: 'b'.repeat(40) },
			{ run: { run_attempt: 4 } },
			{ newer: [{ id: 8, conclusion: 'failure' }] }
		])
			assert.equal((await judge({ workflow, jobs: [macA], ...none })).kind, 'none', workflow);
		const { on } = YAML.parse(readSpelled(abs('github.workflows', workflow)));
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

/** A job that failed at one of its steps; those after it are skipped. */
const failedAt = (name, at, steps) => ({
	...job(name, 'failure'),
	steps: steps.map((step, index) => ({
		name: step,
		conclusion: index < at ? 'success' : index === at ? 'failure' : 'skipped'
	}))
});
const STEPS = ['Set up job', 'Run actions/checkout@v4', 'Run npm ci', 'Run the tests'];

async function withoutTheCode() {
	// GitHub cut the checkout (run 51891336199): nothing of ours ran, so it is asked for again.
	const cut = failedAt('Common / Unit tests (Hotstring TOML formatting)', 1, STEPS);
	const alone = await judge({ jobs: [green, cut, verdict('Common')] });
	assert.deepEqual(alone.posts, [`${PREFIX}/actions/runs/7/rerun-failed-jobs`]);
	assert.ok(alone.text.includes(`- ${cut.name}`));
	const beside = await judge({ jobs: [cut, real] });
	assert.deepEqual(beside.posts, [`${PREFIX}/actions/jobs/${cut.id}/rerun`]);

	// Every later step is ours, a second checkout after it included.
	const late = failedAt('Linux / Build', 2, [STEPS[0], 'Run npm ci', STEPS[1]]);
	for (const own of [failedAt(cut.name, 2, STEPS), failedAt(cut.name, 3, STEPS), late])
		assert.deepEqual((await judge({ jobs: [green, own] })).posts, [], 'a red of ours stays');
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

	// Build waits for the archive that cell hands over: red at that very step, it goes
	// with the missing Mac; red anywhere else, or with every Mac served, it is a red.
	const awaits = 'Await both source-qualified native producer inputs';
	const lane = YAML.parse(readSpelled(abs('github.workflows', 'ci-macos.yml')));
	assert.ok(lane.jobs['package-macos'].steps.some(({ name }) => name === awaits));
	const packaging = (name) => ({
		...job(`macOS / ${lane.jobs['package-macos'].name}`, 'failure'),
		steps: [{ name, conclusion: 'failure' }]
	});
	const waiting = packaging(awaits);
	const unqualified = unstarted(receiving.name);
	for (const jobs of [
		[build, receiving, waiting],
		[unqualified, waiting]
	])
		assert.equal((await judge({ jobs })).kind, 'failed-jobs');
	for (const jobs of [
		[build, packaging('Build, sign and upload the application')],
		[macA, waiting]
	])
		assert.equal((await judge({ jobs })).kind, 'none');

	// Whatever is not exactly that runs nothing again.
	for (const [why, options] of [
		['a pull request', { run: { event: 'pull_request' }, jobs: [macA] }],
		['a cancelled run', { run: { conclusion: 'cancelled' }, jobs: [macA] }],
		['a run still going', { run: { status: 'in_progress' }, jobs: [macA] }],
		['a job cancelled for another reason', { jobs: [job('macOS / x', 'cancelled', 0)] }],
		['a job stopped while it ran', { jobs: [{ ...job('macOS / x', 'cancelled', 3), why: NEVER }] }],
		['a real red alone', { jobs: [real] }]
	])
		assert.deepEqual((await judge(options)).posts, [], `${why} is not run again`);

	// A newer push tests less than a complete run, so it ends nothing, whatever it says.
	for (const conclusion of [null, 'cancelled', 'failure', 'success'])
		assert.equal(
			(await judge({ newer: [{ id: 8, conclusion }], jobs: [macA] })).kind,
			'failed-jobs'
		);
	// A complete run is main's, a prerelease's or one asked by hand.
	for (const run of [{ head_branch: 'main' }, { event: 'workflow_dispatch' }])
		assert.equal((await judge({ run, jobs: [macA] })).kind, 'failed-jobs');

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
 * @param {object} [options] queued is how many polls a later push waits for a place.
 * @returns {Promise<{count: number, posts: string[], waits: number[]}>} The
 *   re-runs, and the pauses made before each and before the end.
 */
async function follow(attempts, { queued = 0, stuck = false, first = 1, workflow } = {}) {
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
		{ repository: 'o/r', runId: String(RUN.id), sha: SHA, branch: 'dev', workflow },
		{
			read: (endpoint) => {
				// Only CI starts on every push: another's newest run may be an older push's.
				if (workflow && endpoint.includes(`/${workflow}/runs?`))
					return { workflow_runs: attempts.length ? [run()] : [] };
				if (workflow && endpoint.includes('/ci.yml/runs?'))
					return { workflow_runs: [{ id: 99, head_sha: SHA }] };
				if (endpoint.includes('/ci.yml/runs?'))
					return {
						workflow_runs: [
							{ id: 8, status: pauses < queued ? 'pending' : 'in_progress', conclusion: null },
							RUN
						]
					};
				if (endpoint.includes('/jobs?')) return { jobs: jobs() };
				if (endpoint.includes('/annotations')) return annotationsOf(jobs(), endpoint);
				return run();
			},
			post: (endpoint) => {
				posts.push(endpoint);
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
			{ repository: 'o/r', runId: '7' },
			{
				read: (endpoint) => {
					const [, name] = /workflows\/([^/]+)\/runs/.exec(endpoint) ?? [];
					// The first read of the run names its commit; the wait for its end fails.
					if (!name && asked.has('ci.yml')) throw new Error('unreadable');
					asked.add(name ?? 'ci.yml');
					return name ? { workflow_runs: [] } : RUN;
				},
				summary: () => {},
				sleep: async () => {}
			}
		),
		/A followed workflow failed/
	);
	assert.deepEqual([...asked], FOLLOWED);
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
	// A push that waits for its place keeps it: the re-run is asked once it has started.
	assert.deepEqual((await follow([[macA], [green]], { queued: 4 })).waits, [4, 4]);
	assert.equal((await follow([], { workflow: FOLLOWED[1] })).count, 0, 'none ends the wait');
	await assert.rejects(follow([[macA]], { stuck: true }), /did not end in time/);
	await assert.rejects(followAll({ repository: 'o/r', runId: '7/x' }, {}), /Invalid run id/);
	console.log('[OK] only jobs GitHub never started run again, three times at most, each named.');
}
decisions()
	.then(withoutTheCode)
	.then(greenWithoutThem)
	.then(moreDecisions)
	.then(recorded)
	.then(otherWorkflows)
	.then(waits)
	.catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

// The workflow: started by a complete run alone, with the least a re-run needs.
const file = rel('github.workflows', 'rerun-unstarted.yml');
const workflow = YAML.parse(readSpelled(abs('github.workflows', 'rerun-unstarted.yml')));
assert.deepEqual(Object.keys(workflow.on), ['workflow_dispatch'], 'no push starts a wait');
assert.equal(workflow.on.workflow_dispatch.inputs.run_id.required, true);
assert.equal(workflow.concurrency, undefined, 'a newer run never ends the wait of another');
const ci = YAML.parse(readSpelled(abs('github.workflows', 'ci.yml')));
assert.match(
	ci.jobs.follow.steps[0].run,
	/workflows\/rerun-unstarted\.yml\/dispatches"[^]*-f "inputs\[run_id\]=\$GITHUB_RUN_ID"/
);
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
	[`node ${rel('tools.ci', 'verdicts/rerun-unstarted.cjs')}`],
	'one step alone holds the token'
);
