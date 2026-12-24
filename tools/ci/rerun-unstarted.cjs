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
 *    minute after a refusal. Each job has its own count, so nothing loops.
 * 3. Each push has its own wait, which a newer push does not end: with several
 *    pushes a day nothing was ever run again. A run is left once a newer one has
 *    finished, since that one tests the same code and has a wait of its own.
 * 4. GitHub re-runs either every failed job of a run or a single one. With a
 *    real red beside them, the missing jobs of the lanes without one are run
 *    again one after the other; those of a red lane are named as left.
 * 5. A cell that failed only because the build it receives never started is not
 *    a red of its own: it runs again with that build.
 * 6. A re-run never takes the place of a push that waits: GitHub keeps one waiting
 *    run a group, the newest to ask. ci.yml gives a re-run a group of its own,
 *    and this still waits until no push is queued before it asks.
 * 7. Every decision is written to the run summary with the job names.
 * 8. It waits for the run from a workflow of the same push. GitHub reads a
 *    workflow_run workflow from the default branch alone, and a release is what
 *    moves main: written that way, this never ran once.
 * 9. Beside CI, the workflows a release depends on: the remap runtime it ships
 *    and the macOS update proof. They start only when their files change, so
 *    their newest run on dev is followed, whichever push started it, by the wait
 *    of the newest push alone: two waits would each count their own tries.
 * 10. The Deploy site run of the ended attempt goes first. It publishes from a
 *    completed run only, and a re-run puts the run back to queued: on 2026-12-24
 *    one Mac nobody had held a tested site for the whole re-run.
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
const REPORTS =
	/ \/ (?:Verdict \((?:All mandatory results|Apple silicon|Not proven on Apple silicon)\)|Verify all lanes and original plan)$/;
const GREEN = new Set(['success', 'skipped', 'neutral']);
// How a run ends once it has tested the code; a cancelled one has not.
const FINISHED = new Set(['success', 'failure']);

// Every push starts the first; the others start for the files they name.
const CI = 'ci.yml';
const FOLLOWED = [CI, 'remap-runtime-build.yml', 'macos-update-proof.yml'];

const MAX_RERUNS = 3;
// Between two refusals of one job: half an hour of polls.
const SPACING_POLLS = 15;
// The run is looked for, then waited for: it may stand behind the run before it.
const POLL_MILLISECONDS = 120000;
const APPEAR_POLLS = 10;
// Enough to see every push newer than the one followed.
const RECENT_RUNS = 30;
// The workflow that publishes the site of each CI attempt once it ended.
const DEPLOY = 'deploy-site.yml';
// GitHub starts it within seconds of that end: past this, there is none.
const DEPLOY_APPEAR_POLLS = 2;
// Its two jobs may take 20 minutes each, and wait for another publication.
const DEPLOY_POLLS = 30;
// GitHub ends a hosted job after six hours; this stops before, with its reason.
const WAIT_POLLS = 165;
// Runs GitHub has not started: they hold the one waiting place of their group.
const QUEUED = new Set(['pending', 'queued', 'waiting', 'requested']);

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

/** How often a job was refused after its first try, by this or another re-run. */
const triesOf = (job, refusals) => refusals.get(job.name).size - 1;

/**
 * Whether GitHub never started a job. A later attempt lists the jobs it did not
 * run as copies, under new ids, maybe without their annotation, but with their
 * end time: that is how a refusal already read is recognized, and counted once.
 * @param {Map<string, Set<string>>} refusals End times by job name; completed here.
 */
function neverStarted(job, annotationsOf, refusals) {
	if (job.conclusion !== 'cancelled' || job.steps.length > 0) return false;
	const known = refusals.get(job.name) ?? new Set();
	if (known.has(job.completed_at)) return true;
	if (!annotationsOf(job).some((message) => NOT_ACQUIRED.test(message))) return false;
	refusals.set(job.name, known.add(job.completed_at));
	return true;
}

/**
 * Decides what to run again.
 * @param {object} run The completed run (Actions API).
 * @param {object[]} runs The newest runs of its workflow on dev.
 * @param {object[]} jobs Jobs of its latest attempt.
 * @param {(job: object) => string[]} annotationsOf Annotation messages of a job.
 * @param {Map<string, Set<string>>} refusals What neverStarted has read so far.
 * @returns {{kind: 'none'|'failed-jobs'|'job', reason: string, jobs: object[], left: object[]}}
 */
function planRerun(run, runs, jobs, annotationsOf, refusals) {
	const none = (reason, left = []) => ({ kind: 'none', reason, jobs: [], left });
	if (run.event !== 'push' || run.head_branch !== 'dev') return none('not a push to dev');
	if (run.status !== 'completed' || !FINISHED.has(run.conclusion))
		return none(`the run ended as ${run.conclusion}`);
	const red = jobs.filter((job) => !GREEN.has(job.conclusion) && !REPORTS.test(job.name));
	const unstarted = red.filter((job) => neverStarted(job, annotationsOf, refusals));
	if (unstarted.length === 0) return none('every job got a runner');
	if (runs.some((one) => one.id > run.id && FINISHED.has(one.conclusion)))
		return none('a newer push has tested the same code', unstarted);
	const maySpend = (job) => triesOf(job, refusals) < MAX_RERUNS;
	const spent = `every one was already run again ${MAX_RERUNS} times`;
	const starved = red.filter((job) => receivesMissingBuild(job, unstarted));
	const failed = red.filter((job) => !unstarted.includes(job) && !starved.includes(job));
	// A run stays green without its Apple silicon cells, and « failed jobs » are then
	// none: each missing one is asked for by itself.
	if (failed.length === 0 && run.conclusion === 'failure') {
		if (!unstarted.some(maySpend)) return none(spent, unstarted);
		return {
			kind: 'failed-jobs',
			reason: 'no job of the run failed on its own',
			jobs: [...unstarted, ...starved],
			left: []
		};
	}
	const reason =
		failed.length === 0
			? 'only Macs GitHub did not have are missing'
			: `${failed.length} job(s) ran and failed, and those are never run again`;
	const redLanes = new Set(failed.map(laneOf));
	const useful = unstarted.filter((job) => !redLanes.has(laneOf(job)));
	if (useful.length === 0) return none(reason, unstarted);
	// The least tried first, so that each gets its turn; then the first GitHub
	// refused, which is the build when the others receive it and follow it.
	const [next] = useful
		.filter(maySpend)
		.sort(
			(one, other) =>
				triesOf(one, refusals) - triesOf(other, refusals) ||
				Date.parse(one.completed_at) - Date.parse(other.completed_at)
		);
	if (!next) return none(spent, unstarted);
	return { kind: 'job', reason, jobs: [next], left: unstarted.filter((job) => job !== next) };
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
		...list(
			plan.kind === 'none'
				? 'Never started and not run again'
				: 'Never started, their turn comes next',
			plan.left
		),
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
 * Whether the site of an ended attempt may still be on its way out. GitHub
 * labels a Deploy site run with main and names no CI run in it, so every one
 * created since the attempt ended counts.
 * @param {string} prefix API prefix of the repository.
 * @param {object[]} jobs Jobs of the ended attempt.
 * @param {number} poll Polls already waited.
 * @param {(endpoint: string) => object} read
 * @returns {boolean}
 */
function isPublishing(prefix, jobs, poll, read) {
	const ended = Math.max(...jobs.map((job) => Date.parse(job.completed_at)));
	if (!Number.isFinite(ended)) throw new Error('A job of the ended run has no end time.');
	const since = read(
		`${prefix}/actions/workflows/${DEPLOY}/runs?event=workflow_run&per_page=${RECENT_RUNS}`
	).workflow_runs.filter((one) => Date.parse(one.created_at) >= ended);
	return since.length === 0
		? poll < DEPLOY_APPEAR_POLLS
		: since.some((one) => one.status !== 'completed');
}

/** The newest runs of a workflow on dev, the newest first. */
const newestRuns = (prefix, workflow, read) =>
	read(`${prefix}/actions/workflows/${workflow}/runs?branch=dev&event=push&per_page=${RECENT_RUNS}`)
		.workflow_runs;

/**
 * Why this wait leaves a run that no single push owns. The earlier waits read
 * its refusals, so here the attempts GitHub counts are the tries.
 * @returns {string|null}
 */
function othersBusiness(run, newestPush, sha) {
	if (newestPush?.head_sha !== sha) return 'the wait of a newer push follows it';
	if (run.run_attempt > MAX_RERUNS) return `the run was already repeated ${MAX_RERUNS} times`;
	return null;
}

/**
 * Decides, and decides again after each wait: for the spacing between two tries,
 * for the pushes that are queued, and for the site of the ended attempt.
 * @param {object} attempt { run, jobs, prefix, workflow, decide, refusals }: the
 *   ended attempt, and decide(runs), its plan beside the newest runs.
 * @param {{read: Function, summary: Function, pause: Function}} io
 * @returns {Promise<object>} The plan to carry out now.
 */
async function planInTurn(attempt, { read, summary, pause }) {
	const { run, jobs, prefix, workflow, decide, refusals } = attempt;
	let runs = newestRuns(prefix, workflow, read);
	let plan = decide(runs);
	const again =
		workflow === CI
			? plan.jobs.some((job) => refusals.get(job.name)?.size > 1)
			: run.run_attempt > 1;
	const spacing = again ? SPACING_POLLS : 0;
	const isQueued = () => runs.some((one) => one.id !== run.id && QUEUED.has(one.status));
	const lastDeployPoll = workflow === CI ? DEPLOY_POLLS : 0;
	const isSiteDue = (poll) => poll < lastDeployPoll && isPublishing(prefix, jobs, poll, read);
	let poll = 0;
	for (; plan.kind !== 'none'; poll += 1) {
		if (poll >= spacing && !isQueued() && !isSiteDue(poll)) break;
		await pause();
		runs = newestRuns(prefix, workflow, read);
		plan = decide(runs);
	}
	const isOutOfPatience = lastDeployPoll > 0 && poll >= lastDeployPoll;
	if (isOutOfPatience && plan.kind !== 'none' && isPublishing(prefix, jobs, poll, read))
		summary(
			`${DEPLOY} has not ended after ${(poll * POLL_MILLISECONDS) / 60000} minutes: run again without it.\n`
		);
	return plan;
}

/**
 * Reads the run, decides and asks GitHub for the re-run.
 * @param {{repository: string, runId: string, workflow?: string, sha?: string}} target
 *   sha is the push this wait belongs to; CI's run belongs to it already.
 * @param {{read: (endpoint: string) => object, post: (endpoint: string) => void,
 *   summary: (text: string) => void, pause: () => Promise<void>}} io
 * @param {Map<string, Set<string>>} [refusals] What the earlier attempts told.
 * @returns {Promise<string>} The kind of re-run asked for.
 */
async function rerunUnstarted({ repository, runId, workflow = CI, sha }, io, refusals = new Map()) {
	if (!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repository || ''))
		throw new Error('Invalid repository.');
	if (!/^[1-9][0-9]{0,19}$/.test(runId || '')) throw new Error('Invalid run id.');
	const { read, post, summary } = io;
	const prefix = `/repos/${repository}`;
	const run = read(`${prefix}/actions/runs/${runId}`);
	const jobs = jobsOf(prefix, runId, read);
	const decide = (runs) => {
		if (workflow !== CI) {
			const stop = othersBusiness(run, newestRuns(prefix, CI, read)[0], sha);
			if (stop) return { kind: 'none', reason: stop, jobs: [], left: [] };
		}
		return planRerun(
			run,
			runs,
			jobs,
			(job) =>
				read(`${prefix}/check-runs/${job.id}/annotations`).map((annotation) => annotation.message),
			refusals
		);
	};
	const plan = await planInTurn({ run, jobs, prefix, workflow, decide, refusals }, io);
	summary(describe(run, plan));
	if (plan.kind === 'failed-jobs') post(`${prefix}/actions/runs/${runId}/rerun-failed-jobs`);
	if (plan.kind === 'job') post(`${prefix}/actions/jobs/${plan.jobs[0].id}/rerun`);
	return plan.kind;
}

/**
 * Waits for an attempt of a run to end: CI's run of one pushed commit, or the
 * newest run on dev of a workflow that not every push starts.
 * @param {{repository: string, sha: string, workflow: string, judged: object|null}}
 *   target judged is the run as last looked at, null for none.
 * @param {{read: (endpoint: string) => object, pause: () => Promise<void>}} io
 * @returns {Promise<object|null>} The run, or null when there is none.
 */
async function completedRun({ repository, sha, workflow, judged }, { read, pause }) {
	if (!/^[a-f0-9]{40}$/.test(sha || '')) throw new Error('Invalid source commit.');
	const pushed = workflow === CI ? `&head_sha=${sha}` : '';
	const query = `branch=dev&event=push${pushed}&per_page=1`;
	for (let poll = 0; ; poll += 1) {
		const run = read(`/repos/${repository}/actions/workflows/${workflow}/runs?${query}`)
			.workflow_runs?.[0];
		const isJudged = run?.id === judged?.id && run?.run_attempt === judged?.run_attempt;
		if (run?.status === 'completed' && !isJudged) return run;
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
	const pause = async () => {
		if (++polls > WAIT_POLLS) throw new Error(`The run of ${workflow} did not end in time.`);
		await io.sleep();
	};
	const refusals = new Map();
	let judged = null;
	for (let count = 0; ; count += 1) {
		const run = await completedRun({ repository, sha, workflow, judged }, { read: io.read, pause });
		if (run === null) {
			io.summary(`${workflow}: no run to follow.\n`);
			return count;
		}
		judged = run;
		const target = { repository, runId: String(run.id), workflow, sha };
		if ((await rerunUnstarted(target, { ...io, pause }, refusals)) === 'none') return count;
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
