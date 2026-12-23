// tools/ci/rerun-unstarted.cjs

/**
 * ==============================================================================
 * MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * After a red CI run of dev, runs once more the jobs no hosted runner took. In
 * six of seven runs of 2026-12-21 and 22 GitHub had no arm64 Mac for at least
 * one job: it was cancelled after 15 minutes without a single step, its lane
 * was red whatever the code did, and no later run could be narrowed.
 *
 * FEATURES & RATIONALE:
 * 1. Only a job GitHub itself declares not acquired qualifies: cancelled, no
 *    step, and that annotation. A job that ran and failed is never run again.
 * 2. Three times at most, half an hour apart (maintainer, 2026-12-23): half the
 *    Apple silicon jobs were refused that day, and a machine is no likelier the
 *    minute after a refusal. GitHub counts the attempts, so nothing loops.
 * 3. A run a newer push follows is left alone: that push tests the same code,
 *    and a re-run would take its place in the queue.
 * 4. GitHub re-runs either every failed job of a run or a single one. With a
 *    real red beside them, only a job that is alone in keeping its lane from
 *    green is worth its re-run; the others are named as left.
 * 5. A cell that failed only because the build it receives never started is not
 *    a red of its own: it runs again with that build.
 * 6. Every decision is written to the run summary with the job names.
 * 7. It waits for the run from a workflow of the same push. GitHub reads a
 *    workflow_run workflow from the default branch alone, and a release is what
 *    moves main: written that way, this never ran once.
 * 8. Beside CI, the workflows a release depends on: the remap runtime it ships
 *    and the macOS update proof. They start only when their files change, so
 *    their newest run on dev is followed, whichever push started it.
 *
 * USAGE (rerun-unstarted.yml): SOURCE_SHA=<pushed commit> node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { execFileSync } = require('node:child_process');
const { API_PAGE_SIZE } = require('./github-api-page.cjs');
const { readGitHubApi } = require('./github-api-read.cjs');
const Handoff = require('./managed-ollama-handoff.cjs');

const NOT_ACQUIRED = /not acquired by Runner of type hosted/;
// Jobs that run whatever happened before them and only report it.
const REPORTS = / \/ (?:Verdict \(All mandatory results\)|Verify all lanes and original plan)$/;
const GREEN = new Set(['success', 'skipped', 'neutral']);

// Every push starts the first; the others start for the files they name.
const CI = 'ci.yml';
const FOLLOWED = [CI, 'remap-runtime-build.yml', 'macos-update-proof.yml'];

const MAX_RERUNS = 3;
// Between a refused re-run and the next one: half an hour of polls.
const SPACING_POLLS = 15;
// The run is looked for, then waited for: it may stand behind the run before it.
const POLL_MILLISECONDS = 120000;
const APPEAR_POLLS = 10;
// GitHub ends a hosted job after six hours; this stops before, with its reason.
const WAIT_POLLS = 165;

/** The lane of a job, the part of its name before the first separator. */
const laneOf = (job) => job.name.split(' / ')[0];

/**
 * Whether a red job is the cell that receives a build no runner took: it
 * refuses the missing build, so its red says nothing of the code.
 */
function receivesMissingBuild(job, unstarted) {
	return ['arm64', 'amd64'].some(
		(architecture) =>
			job.name.endsWith(` / ${Handoff.qualifierJobSuffix(architecture)}`) &&
			unstarted.some((o) => o.name.endsWith(` / ${Handoff.producerJobSuffix(architecture)}`))
	);
}

/**
 * Decides what to run again.
 * @param {object} run The completed run (Actions API).
 * @param {number} newestRun Id of its workflow's newest run of dev.
 * @param {object[]} jobs Jobs of its latest attempt.
 * @param {(job: object) => string[]} annotationsOf Annotation messages of a job.
 * @returns {{kind: 'none'|'failed-jobs'|'job', reason: string, jobs: object[], left: object[]}}
 */
function planRerun(run, newestRun, jobs, annotationsOf) {
	const none = (reason, left = []) => ({ kind: 'none', reason, jobs: [], left });
	if (run.event !== 'push' || run.head_branch !== 'dev') return none('not a push to dev');
	if (run.status !== 'completed' || run.conclusion !== 'failure')
		return none(`the run ended as ${run.conclusion}`);
	if (run.run_attempt > MAX_RERUNS) return none(`the run was already repeated ${MAX_RERUNS} times`);
	const red = jobs.filter((job) => !GREEN.has(job.conclusion) && !REPORTS.test(job.name));
	const unstarted = red.filter(
		(job) =>
			job.conclusion === 'cancelled' &&
			job.steps.length === 0 &&
			annotationsOf(job).some((message) => NOT_ACQUIRED.test(message))
	);
	if (unstarted.length === 0) return none('every job got a runner');
	if (run.id !== newestRun) return none('a newer push tests the same code', unstarted);
	const starved = red.filter((job) => receivesMissingBuild(job, unstarted));
	const failed = red.filter((job) => !unstarted.includes(job) && !starved.includes(job));
	if (failed.length === 0)
		return {
			kind: 'failed-jobs',
			reason: 'no job of the run failed on its own',
			jobs: [...unstarted, ...starved],
			left: []
		};
	const alone = unstarted.find((job) => red.every((o) => o === job || laneOf(o) !== laneOf(job)));
	const reason = `${failed.length} job(s) ran and failed, and those are never run again`;
	if (!alone) return none(reason, unstarted);
	return { kind: 'job', reason, jobs: [alone], left: unstarted.filter((job) => job !== alone) };
}

/** Renders a decision for the run summary. */
function describe(run, plan) {
	const list = (title, jobs) =>
		jobs.length ? [``, `${title}:`, ``, ...jobs.map((job) => `- ${job.name}`)] : [];
	return [
		'## Jobs GitHub never started',
		'',
		`${run.name} run [${run.id}](${run.html_url}), attempt ${run.run_attempt}: ${plan.reason}.`,
		...list('Run again', plan.jobs),
		...list('Never started and not run again', plan.left),
		''
	].join('\n');
}

/** Reads every job of a run's latest attempt. */
function jobsOf(prefix, id, read) {
	const jobs = [];
	for (let page = 1; ; page += 1) {
		const answer = read(
			`${prefix}/actions/runs/${id}/jobs?filter=latest&per_page=${API_PAGE_SIZE}&page=${page}`
		);
		if (!Array.isArray(answer.jobs)) throw new Error('The job listing is malformed.');
		jobs.push(...answer.jobs);
		if (answer.jobs.length < API_PAGE_SIZE) return jobs;
	}
}

/**
 * Reads the run, decides and asks GitHub for the re-run.
 * @param {{repository: string, runId: string, workflow?: string}} target
 * @param {{read: (endpoint: string) => object, post: (endpoint: string) => void,
 *   summary: (text: string) => void}} io
 * @returns {string} The kind of re-run asked for.
 */
function rerunUnstarted({ repository, runId, workflow = CI }, { read, post, summary }) {
	if (!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repository || ''))
		throw new Error('Invalid repository.');
	if (!/^[1-9][0-9]{0,19}$/.test(runId || '')) throw new Error('Invalid run id.');
	const prefix = `/repos/${repository}`;
	const run = read(`${prefix}/actions/runs/${runId}`);
	const newest = read(
		`${prefix}/actions/workflows/${workflow}/runs?branch=dev&event=push&per_page=1`
	).workflow_runs?.[0];
	const plan = planRerun(run, newest?.id, jobsOf(prefix, runId, read), (job) =>
		read(`${prefix}/check-runs/${job.id}/annotations`).map((annotation) => annotation.message)
	);
	summary(describe(run, plan));
	if (plan.kind === 'failed-jobs') post(`${prefix}/actions/runs/${runId}/rerun-failed-jobs`);
	if (plan.kind === 'job') post(`${prefix}/actions/jobs/${plan.jobs[0].id}/rerun`);
	return plan.kind;
}

/**
 * Waits for an attempt of a run to end: CI's run of one pushed commit, or the
 * newest run on dev of a workflow that not every push starts.
 * @param {{repository: string, sha: string, after: number, workflow?: string}}
 *   target after is the newest attempt already judged, 0 for none.
 * @param {{read: (endpoint: string) => object, pause: () => Promise<void>}} io
 * @returns {Promise<object|null>} The run, or null when there is none.
 */
async function completedRun({ repository, sha, after, workflow }, { read, pause }) {
	if (!/^[a-f0-9]{40}$/.test(sha || '')) throw new Error('Invalid source commit.');
	const pushed = workflow === CI ? `&head_sha=${sha}` : '';
	const query = `branch=dev&event=push${pushed}&per_page=1`;
	for (let poll = 0; ; poll += 1) {
		const run = read(`/repos/${repository}/actions/workflows/${workflow}/runs?${query}`)
			.workflow_runs?.[0];
		if (run?.status === 'completed' && run.run_attempt > after) return run;
		if (!run && poll >= APPEAR_POLLS) return null;
		await pause();
	}
}

/**
 * Follows one workflow's run: judges each attempt once it ended, and asks for
 * the next one while only missing machines keep it red.
 * @param {{repository: string, sha: string, workflow?: string}} target
 * @param {{read: (endpoint: string) => object, post: (endpoint: string) => void,
 *   summary: (text: string) => void, sleep: () => Promise<void>}} io
 * @returns {Promise<number>} How many times it was run again.
 */
async function followRun({ repository, sha, workflow = CI }, io) {
	let polls = 0;
	let judged = 0;
	const pause = async () => {
		if (++polls > WAIT_POLLS) throw new Error(`The run of ${workflow} did not end in time.`);
		await io.sleep();
	};
	for (let count = 0; ; count += 1) {
		const run = await completedRun(
			{ repository, sha, after: judged, workflow },
			{ read: io.read, pause }
		);
		if (run === null) {
			io.summary(`${workflow}: no run to follow.\n`);
			return count;
		}
		// The newest run of another workflow may already have been run again.
		judged = run.run_attempt;
		if (judged > 1 && judged <= MAX_RERUNS && run.conclusion === 'failure')
			for (let poll = 0; poll < SPACING_POLLS; poll += 1) await pause();
		if (rerunUnstarted({ repository, runId: String(run.id), workflow }, io) === 'none')
			return count;
	}
}

/** Follows every workflow; one that fails to be read leaves the others followed. */
async function followAll(target, io) {
	const ended = await Promise.allSettled(
		FOLLOWED.map((workflow) => followRun({ ...target, workflow }, io))
	);
	const errors = ended.filter((end) => end.status === 'rejected').map((end) => end.reason);
	if (errors.length > 0) throw new AggregateError(errors, 'A followed workflow failed.');
}

module.exports = { FOLLOWED, rerunUnstarted, followRun, followAll };

if (require.main === module)
	followAll(
		{ repository: process.env.GITHUB_REPOSITORY, sha: process.env.SOURCE_SHA },
		{
			read: readGitHubApi,
			post: (endpoint) =>
				execFileSync('gh', ['api', '--method', 'POST', endpoint], { stdio: 'inherit' }),
			summary: (text) => {
				console.log(text);
				if (process.env.GITHUB_STEP_SUMMARY)
					fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, text);
			},
			sleep: () => new Promise((resolve) => setTimeout(resolve, POLL_MILLISECONDS))
		}
	).catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});
