// tools/test/test-site-admission-refusals.cjs

/**
 * ==============================================================================
 * MODULE: Site Deployment Admission Refusal Tests
 * DESCRIPTION:
 * Admission alone lets a Pages deployment write a site. These give it one wrong
 * thing at a time, in the API answers, the run identity, the admission file and
 * the job listing, and read the refusal it answers.
 *
 * ROOT CAUSE ENCODED:
 * Many refusals could be deleted with every control green: no control sent the
 * input that only they refuse.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const subject = require('../ci/release/site-deploy-admission.cjs');
const controls = require('./fixtures/site-deploy-admission-controls.cjs');

const { fixture, reader, producerPlan } = controls;
const REPOSITORY = subject.REPOSITORY;
const SHA = 'a'.repeat(40);
const OTHER = 'd'.repeat(40);
const PAGE = require('../ci/runner/github-api-page.cjs').API_PAGE_SIZE;
const CENSUS_LIMIT = 1000;

const refused = (action, reason, label) => assert.rejects(async () => action(), reason, label);

// ==================================================
// ======= 1/ The API census ========================
// ==================================================

const rows = (count, first = 1) => Array.from({ length: count }, (_, at) => ({ id: first + at }));

/** A listing of `total` records, answering page by page; `change` alters one answer. */
function listing(total, change = (answer) => answer) {
	const calls = [];
	return {
		calls,
		readApi(endpoint) {
			calls.push(endpoint);
			const page = Number(endpoint.match(/[?&]page=(\d+)$/)[1]);
			const count = Math.max(0, Math.min(PAGE, total - (page - 1) * PAGE));
			const answer = { total_count: total, jobs: rows(count, (page - 1) * PAGE + 1) };
			return change(answer, page, calls.length);
		}
	};
}

const collect = (api, endpoint = '/x') => subject.collect(api.readApi, endpoint, 'jobs');

async function census() {
	assert.deepEqual(await collect(listing(0)), []);
	const whole = listing(CENSUS_LIMIT);
	assert.equal((await collect(whole)).length, CENSUS_LIMIT);
	assert.equal(whole.calls[0], `/x?per_page=${PAGE}&page=1`);
	const filtered = listing(1);
	await collect(filtered, '/x?filter=all');
	assert.equal(filtered.calls[0], `/x?filter=all&per_page=${PAGE}&page=1`);
	const changed = /API census changed or is malformed/;
	for (const [total, label] of [
		[CENSUS_LIMIT + 1, 'too many'],
		[-1, 'negative'],
		['1', 'a text']
	]) {
		const api = listing(1, (answer) => ({ ...answer, total_count: total }));
		await refused(() => collect(api), /API census exceeds bounds/, label);
	}
	await refused(() => collect(listing(1, () => ({ total_count: 1 }))), changed, 'no list');
	const long = listing(PAGE + 1, () => ({ total_count: PAGE + 1, jobs: rows(PAGE + 1) }));
	await refused(() => collect(long), changed, 'an oversized page');
	const extra = listing(1, () => ({ total_count: 1, jobs: rows(2) }));
	await refused(() => collect(extra), /census has extra records/);
	// A server that answers full pages for ever is still asked a bounded number of times.
	const endless = (total) =>
		listing(1, (answer, page) => ({ total_count: total, jobs: rows(PAGE, (page - 1) * PAGE + 1) }));
	const full = listing(CENSUS_LIMIT);
	assert.equal((await collect(full)).length, CENSUS_LIMIT);
	assert.equal(full.calls.length, Math.ceil(CENSUS_LIMIT / PAGE));
	const past = endless(CENSUS_LIMIT - 1);
	await refused(() => collect(past), /census has extra records/);
	assert.equal(past.calls.length, Math.ceil(CENSUS_LIMIT / PAGE));
	// A listing that moves between pages is read again from page one, three times in all.
	const moving = (passes) => {
		let started = 0;
		return listing(PAGE + 1, (answer, page) => {
			if (page === 1) started += 1;
			const moved = page === 2 && started <= passes;
			return moved ? { ...answer, total_count: PAGE + 2 } : answer;
		});
	};
	assert.equal((await collect(moving(2))).length, PAGE + 1);
	const still = moving(9);
	await refused(() => collect(still), changed);
	assert.equal(still.calls.length, 6);
	const job = { run_attempt: 2, started_at: 'x' };
	const earlier = { job: { run_attempt: 1, started_at: 'x' } };
	// Without both times a job cannot be recognised as a copy of an earlier one.
	assert.equal(subject.producingAttempt(job, [earlier, { job }]), '2');
}

// ==================================================
// ======= 2/ The identity of the current run =======
// ==================================================

const ENV = Object.freeze({
	GITHUB_ACTIONS: 'true',
	GITHUB_REPOSITORY: REPOSITORY,
	GITHUB_REPOSITORY_ID: '11',
	GITHUB_RUN_ID: '123',
	GITHUB_RUN_ATTEMPT: '2',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_WORKFLOW: 'CI',
	GITHUB_SHA: SHA
});

const current = (env, change = () => {}) => {
	const model = fixture();
	change(model);
	return subject.readCurrentRun(env, reader(model).readApi);
};

async function currentRun() {
	await current(ENV);
	for (const [key, value, reason] of [
		['GITHUB_SHA', 'abc', /invalid actual source SHA/],
		['GITHUB_SHA', [SHA], /invalid actual source SHA/],
		['GITHUB_RUN_ID', 123, /canonical actual CI identity/],
		['GITHUB_EVENT_NAME', '', /actual CI event is required/],
		['GITHUB_EVENT_NAME', 7, /actual CI event is required/],
		['GITHUB_WORKFLOW', 'Other', /canonical CI workflow and API reader/]
	]) {
		await refused(() => current({ ...ENV, [key]: value }), reason, key);
	}
	await refused(() => subject.readCurrentRun(ENV), /canonical CI workflow and API reader/);
	// One character names an event, a branch or a repository as well as many.
	const short = (model) => {
		Object.assign(model.run, { event: 'p', head_branch: 'b' });
		model.run.head_repository.full_name = 'r';
	};
	await current({ ...ENV, GITHUB_EVENT_NAME: 'p' }, short);
	// A pull request's head is not the checked-out merge, so only its shape counts.
	const pull = { ...ENV, GITHUB_EVENT_NAME: 'pull_request' };
	const asPull = (change) => (model) => {
		model.run.event = 'pull_request';
		change(model.run);
	};
	for (const [change, reason] of [
		[(run) => (run.head_sha = 'abc'), /invalid API head SHA/],
		[(run) => (run.head_sha = [SHA]), /invalid API head SHA/],
		[(run) => (run.head_branch = ''), /missing API head branch/],
		[(run) => (run.head_branch = ['dev']), /missing API head branch/],
		[(run) => (run.head_repository.full_name = ''), /missing API head repository/],
		[(run) => (run.head_repository.full_name = ['a/b']), /missing API head repository/]
	]) {
		await refused(() => current(pull, asPull(change)), reason, String(reason));
	}
}

// ==================================================
// ======= 3/ The receipt writers ===================
// ==================================================

const IDENTITY = { head_sha: SHA, run_id: '123', run_attempt: '2' };

const select = (change = () => {}, identity = IDENTITY) => {
	const model = fixture();
	change(model);
	return subject.selectSiteJobs(identity, reader(model).readApi);
};

async function writers() {
	await select();
	for (const [identity, reason] of [
		[{ ...IDENTITY, extra: 1 }, /closed deployment admission keys/],
		[{ ...IDENTITY, head_sha: 'abc' }, /invalid API head SHA/],
		[{ ...IDENTITY, head_sha: [SHA] }, /invalid API head SHA/],
		[{ ...IDENTITY, run_id: 123 }, /canonical run identity/],
		[{ ...IDENTITY, run_attempt: 2 }, /canonical run identity/]
	]) {
		await refused(() => select(undefined, identity), reason, JSON.stringify(identity));
	}
	await refused(() => subject.selectSiteJobs(IDENTITY), /missing API reader/);
	// GitHub caps a job's steps at the census bound, which is still admitted.
	const steps = (count) => (model) => {
		const listed = model.jobs[0].steps;
		while (listed.length < count) listed.push({ name: 'step ' + listed.length });
	};
	await select(steps(CENSUS_LIMIT));
	await refused(() => select(steps(CENSUS_LIMIT + 1)), /oversized stage writer metadata/);
	const tested = (model) => model.jobs.find((job) => job.id === 250);
	await refused(
		() => select((model) => (tested(model).run_attempt = 3)),
		/future site test job attempt/
	);
	await refused(
		() => select((model) => model.jobs.push({ ...tested(model), id: 260 })),
		/duplicate site test job/
	);
	// GitHub can list a job twice when it started it once: the record no machine
	// took is left out when its twin of the same second ended, and only then.
	const twin =
		(phantom = {}, ended = {}) =>
		(model) => {
			const job = Object.assign(tested(model), { created_at: '2026-01-01T00:00:00Z' }, ended);
			model.jobs.push({
				...job,
				id: 260,
				status: 'queued',
				conclusion: null,
				completed_at: null,
				runner_id: null,
				steps: [],
				...phantom
			});
		};
	await select(twin());
	// A listing shows the twin's steps on the record that never started.
	const ran = () => [{ name: 'Set up job', conclusion: 'success' }];
	await select(twin({ steps: ran() }, { steps: ran() }));
	for (const phantom of [
		{ status: 'in_progress' },
		{ conclusion: 'cancelled' },
		{ completed_at: '2026-01-01T00:01:00Z' },
		{ runner_id: 4 },
		{ steps: [{ name: 'Set up job' }] },
		{ created_at: '2026-01-01T00:00:01Z' }
	])
		await refused(() => select(twin(phantom)), /duplicate site test job/, JSON.stringify(phantom));
	await refused(() => select(twin({}, { conclusion: 'failure' })), /is not successful/);
	await refused(() => select(twin({}, { status: 'in_progress' })), /duplicate site test job/);
	await refused(
		() => select((model) => (model.jobs = model.jobs.filter((job) => job.id !== 201))),
		/missing stage job name for an authored target/
	);
}

// ==================================================
// ======= 4/ Admitting a producer ==================
// ==================================================

const admit = (model, { plan, report, readApi, selection } = {}) =>
	subject.admitProducer(
		selection === undefined ? model.selection : selection,
		readApi || reader(model).readApi,
		report,
		plan === undefined ? producerPlan(model.selection) : plan
	);

async function producer() {
	const model = fixture();
	const closed = /expected closed object/;
	await refused(() => admit(model, { selection: null }), closed);
	await refused(() => admit(model, { selection: Object.assign([], model.selection) }), closed);
	const listed = { ...model.selection, trigger: { kind: 'manual', run_id: ['123'] } };
	await refused(() => admit(model, { selection: listed }), /invalid positive ID/);
	const each = [
		[(m) => (m.run.id = 124), /foreign run\./],
		[(m) => (m.run.head_sha = 'abc'), /invalid producer source/],
		[(m) => (m.run.head_sha = [SHA]), /invalid producer source/],
		[(m) => (m.artifacts[1].id = m.artifacts[0].id), /duplicate API record/]
	];
	for (const [change, reason] of each) {
		const changed = fixture();
		changed.selection.trigger = { kind: 'manual', run_id: '123' };
		change(changed);
		await refused(() => admit(changed), reason, String(reason));
	}
	await refused(
		() => admit(model, { plan: { ...producerPlan(model.selection), extra: 1 } }),
		/shape/
	);
	await changedMeanwhile();
	await reports();
}

/** What the run says at the end must be what it said at the start. */
async function changedMeanwhile() {
	const after = (key, value, going) => {
		const model = fixture('dev');
		if (going) Object.assign(model.run, { status: 'in_progress', conclusion: null });
		if (going)
			model.latestJobs = [
				{ id: 900, name: 'Common / Verdict (All mandatory results)', conclusion: 'success' }
			];
		model.finalRun = { ...model.run, [key]: value };
		return admit(model);
	};
	const changed = /producer changed during metadata admission/;
	for (const [key, value] of [
		['id', 124],
		['head_sha', OTHER],
		['head_branch', 'main'],
		['run_attempt', 3],
		['workflow_id', 78],
		['event', 'workflow_dispatch'],
		['status', 'queued'],
		['conclusion', 'cancelled']
	]) {
		await refused(() => after(key, value), changed, key);
	}
	// Another lane may end a run that already publishes.
	assert.equal((await after('status', 'completed', true)).target, 'dev');
	await refused(() => after('head_sha', OTHER, true), changed);
}

async function reports() {
	const said = [];
	const report = (line) => said.push(line);
	await admit(fixture(), { report });
	assert.match(said[0], /^Site publication gated by run 123 \(success\) on: Common \//);
	const model = fixture('dev');
	Object.assign(model.run, { status: 'in_progress', conclusion: null });
	model.latestJobs = [
		{ id: 900, name: 'Common / Verdict (All mandatory results)', conclusion: 'success' }
	];
	await admit(model, { report });
	assert.match(said[1], /^Site publication gated by run 123 \(still going\) on: /);
}

// ==================================================
// ======= 5/ A site reused from an earlier run =====
// ==================================================

const SKIPPING = {
	CI_PLAN_COMMON_SITE: 'false',
	CI_PLAN_SITE_SOURCE_RUN: '120',
	CI_PLAN_SITE_SOURCE_SHA: OTHER
};

async function reused() {
	const model = fixture('dev');
	const plan = producerPlan(model.selection, SKIPPING);
	const source = () => ({ ...structuredClone(model.run), id: 120, head_sha: OTHER });
	const read =
		(run, jobs = []) =>
		async (endpoint) =>
			endpoint.endsWith('/runs/120') ? run : { total_count: jobs.length, jobs };
	const producerRun = model.run;
	const chosen = (run, jobs) => subject.siteSourceRun(producerRun, plan, read(run, jobs));
	assert.deepEqual(await chosen(source()), { run: source(), reused: true });
	const foreign = /foreign reused site run repository/;
	const stale = /not a completed CI push of the same branch and named source/;
	for (const [change, reason] of [
		[(run) => (run.id = 121), /foreign reused site run\./],
		[(run) => (run.repository.full_name = 'a/b'), foreign],
		[(run) => (run.head_repository.full_name = 'a/b'), foreign],
		[(run) => (run.repository.id = 12), foreign],
		[(run) => (run.event = 'workflow_dispatch'), stale],
		[(run) => (run.status = 'in_progress'), stale],
		[(run) => (run.head_branch = 'main'), stale],
		[(run) => (run.conclusion = 'cancelled'), stale],
		[(run) => (run.head_sha = SHA), stale],
		[(run) => (run.workflow_id = 78), stale]
	]) {
		const run = source();
		change(run);
		await refused(() => chosen(run), reason, String(change));
	}
	// Every job of the site chain must have been left out by the producer.
	for (const name of [
		'Common / E2E tests (Shared UI rendering)',
		'Common / E2E tests (Studio layout editor)',
		'Common / Build',
		'Common / Install and launch'
	]) {
		for (const listed of [name, name + ' (lot)']) {
			const jobs = [{ id: 1, name: listed, conclusion: 'success' }];
			await refused(() => chosen(source(), jobs), {
				message:
					'Site deployment admission refused: a site job ran although the producer plan ' +
					`skipped the site chain: ${name}.`
			});
		}
	}
	// Only the job of that name, or its matrix cells, belongs to the chain.
	const neighbour = [{ id: 1, name: 'Common / Builder', conclusion: 'success' }];
	assert.equal((await chosen(source(), neighbour)).reused, true);
	const skipped = [{ id: 1, name: 'Common / Build (lot)', conclusion: 'skipped' }];
	assert.equal((await chosen(source(), skipped)).reused, true);
}

/** A producer that skipped the chain publishes the named run, and says which. */
async function reusedAdmission() {
	const model = fixture('dev');
	const source = fixture('dev');
	source.run.id = 120;
	source.run.head_sha = OTHER;
	for (const job of source.jobs) Object.assign(job, { run_id: 120, head_sha: OTHER });
	for (const artifact of source.artifacts)
		Object.assign(artifact.workflow_run, { id: 120, head_sha: OTHER });
	const own = reader(model).readApi;
	const earlier = reader(source).readApi;
	const readApi = async (endpoint) => {
		if (endpoint.includes('/runs/120')) return earlier(endpoint.replace('/runs/120', '/runs/123'));
		if (endpoint.includes('/runs/123/jobs')) return { total_count: 0, jobs: [] };
		return own(endpoint);
	};
	const said = [];
	const admitted = await admit(model, {
		plan: producerPlan(model.selection, SKIPPING),
		readApi,
		report: (line) => said.push(line)
	});
	assert.equal(admitted.run_id, '120');
	assert.equal(admitted.producer_run_id, '123');
	assert.match(
		said[0],
		/^Run 123 skipped the site chain by its plan \(no site input changed\); it publishes the site run 120 tested, gated by run 120 \(success\) on: /
	);
}

async function main() {
	await census();
	await currentRun();
	await writers();
	await producer();
	await reused();
	await reusedAdmission();
	console.log('Site deployment admission refusals: passed.');
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
