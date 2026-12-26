// tools/ci/verdicts/rerun-unstarted.cjs

/**
 * ==============================================================================
 * MODULE: Re-run of the Jobs GitHub Never Started
 * DESCRIPTION:
 * After a complete run of CI, runs once more the jobs no hosted runner took. In
 * six of seven runs of 2026-12-21 and 22 GitHub had no arm64 Mac for at least
 * one job: it was canceled after 15 minutes without a single step, its lane
 * was red whatever the code did, and no later run could be narrowed.
 *
 * FEATURES & RATIONALE:
 * 1. Only a job that ran nothing of ours qualifies: GitHub declares it not acquired
 *    (canceled, no step, and that annotation), or its checkout failed, so that it
 *    never received the code (maintainer, 2026-12-26: a network cut of GitHub had
 *    held a prerelease back). A job whose own steps ran and failed never is.
 * 2. Three times at most, half an hour apart (maintainer, 2026-12-23): half the
 *    Apple silicon jobs were refused that day, and a machine is no likelier the
 *    minute after a refusal. Each job has its own count, so nothing loops.
 * 3. A complete run starts its own wait (ci.yml, job follow), which nothing newer
 *    ends: a dev push uses no machine that is rarely served, so it tests less
 *    and takes nothing over (maintainer, 2026-12-24).
 * 4. GitHub re-runs either every failed job of a run or a single one. With a
 *    real red beside them, the missing jobs of the lanes without one are run
 *    again one after the other; those of a red lane are named as left.
 * 5. A cell that failed only because the build it receives never started is not
 *    a red of its own: it runs again with that build. So does the Build of the
 *    application, which waits for the Ollama archive of a Mac GitHub never gave.
 * 6. A re-run never takes the place of a push that waits: GitHub keeps one waiting
 *    run a group, the newest to ask. ci.yml gives a re-run a group of its own,
 *    and this still waits until no push is queued before it asks.
 * 7. Every decision is written to the run summary with the job names.
 * 8. It waits beside the run, in a workflow of its own: GitHub runs no job again
 *    before its run has ended.
 * 9. Beside CI, the workflows a release depends on: the remap runtime it ships
 *    and the macOS update proof. They start only when their files change, so
 *    their newest run on the branch is followed, whichever push started it.
 *
 * USAGE (rerun-unstarted.yml): RUN_ID=<run of CI> node <this file>
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const { execFileSync } = require('node:child_process');
const { API_PAGE_SIZE } = require('../runner/github-api-page.cjs');
const { readGitHubApi } = require('../runner/github-api-read.cjs');
const Handoff = require('../release/managed-ollama-handoff.cjs');

const NOT_ACQUIRED = /not acquired by Runner of type hosted/;
// The step that brings the code, and the one GitHub runs before it.
const CHECKOUT = /^Run actions\/checkout@/;
const SET_UP = 'Set up job';
// Jobs that run whatever happened before them and only report it.
const REPORTS =
	/ \/ (?:Verdict \((?:All mandatory results|Apple silicon|Not proven on Apple silicon)\)|Verify all lanes and original plan)$/;
const GREEN = new Set(['success', 'skipped', 'neutral']);
// How a run ends once it has tested the code; a canceled one has not.
const FINISHED = new Set(['success', 'failure']);

// The complete run itself; the others start for the files they name.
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
// GitHub ends a hosted job after six hours; this stops before, with its reason.
const WAIT_POLLS = 165;
// Runs GitHub has not started: they hold the one waiting place of their group.
const QUEUED = new Set(['pending', 'queued', 'waiting', 'requested']);

// The step of Build that waits for the archives of the Managed Ollama cells.
const AWAITS_ARCHIVES = 'Await both source-qualified native producer inputs';

/** The lane of a job, the part of its name before the first separator. */
const laneOf = (job) => job.name.split(' / ')[0];

/**
 * Whether a red job is the cell that receives a build no runner took: it
 * refuses the missing build, so its red says nothing of the code.
 */
function receivesMissingBuild(job, unstarted) {
	const isMissing = (suffix) => unstarted.some((one) => one.name.endsWith(` / ${suffix}`));
	const isAwaiting = job.steps.some(
		({ name, conclusion }) => name === AWAITS_ARCHIVES && conclusion === 'failure'
	);
	return ['arm64', 'amd64'].some((architecture) => {
		const qualifier = Handoff.qualifierJobSuffix(architecture);
		const isBuildMissing = isMissing(Handoff.producerJobSuffix(architecture));
		return isAwaiting
			? isBuildMissing || isMissing(qualifier)
			: isBuildMissing && job.name.endsWith(` / ${qualifier}`);
	});
}

/**
 * Whether a job ended before it held the code: its checkout is the first step that
 * failed, and nothing but GitHub's own preparation came before.
 */
function neverReceivedTheCode({ conclusion, steps }) {
	if (conclusion !== 'failure') return false;
	const [first] = steps.filter(({ name }) => name !== SET_UP);
	return first !== undefined && CHECKOUT.test(first.name) && first.conclusion === 'failure';
}

/** How often a job was refused after its first try, by this or another re-run. */
const triesOf = (job, refusals) => refusals.get(job.name).size - 1;

/**
 * Whether GitHub never started a job, or never gave it the code. A later attempt lists the jobs it did not
 * run as copies, under new ids, maybe without their annotation, but with their
 * end time: that is how a refusal already read is recognized, and counted once.
 * @param {Map<string, Set<string>>} refusals End times by job name; completed here.
 */
function neverStarted(job, annotationsOf, refusals) {
	const isWithoutCode = neverReceivedTheCode(job);
	if (!isWithoutCode && (job.conclusion !== 'cancelled' || job.steps.length > 0)) return false;
	const known = refusals.get(job.name) ?? new Set();
	if (known.has(job.completed_at)) return true;
	if (!isWithoutCode && !annotationsOf(job).some((message) => NOT_ACQUIRED.test(message)))
		return false;
	refusals.set(job.name, known.add(job.completed_at));
	return true;
}

/**
 * Decides what to run again.
 * @param {object} run The completed run (Actions API).
 * @param {object[]} newer Newer runs of its workflow that test the same files.
 * @param {object[]} jobs Jobs of its latest attempt.
 * @param {(job: object) => string[]} annotationsOf Annotation messages of a job.
 * @param {Map<string, Set<string>>} refusals What neverStarted has read so far.
 * @returns {{kind: 'none'|'failed-jobs'|'job', reason: string, jobs: object[], left: object[]}}
 */
function planRerun(run, newer, jobs, annotationsOf, refusals) {
	const none = (reason, left = []) => ({ kind: 'none', reason, jobs: [], left });
	if (run.event === 'pull_request') return none('a pull request is never run again');
	if (run.status !== 'completed' || !FINISHED.has(run.conclusion))
		return none(`the run ended as ${run.conclusion}`);
	const red = jobs.filter((job) => !GREEN.has(job.conclusion) && !REPORTS.test(job.name));
	const unstarted = red.filter((job) => neverStarted(job, annotationsOf, refusals));
	if (unstarted.length === 0) return none('every job got a runner and the code');
	if (newer.some((one) => one.id > run.id && FINISHED.has(one.conclusion)))
		return none('a newer push has tested the same files', unstarted);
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

/** The newest runs that pushes of a branch started, the newest first. */
const newestRuns = (prefix, workflow, branch, read) =>
	read(
		`${prefix}/actions/workflows/${workflow}/runs?branch=${encodeURIComponent(branch)}&event=push&per_page=${RECENT_RUNS}`
	).workflow_runs;

/**
 * Why this wait leaves a run it does not own. The earlier waits read
 * its refusals, so here the attempts GitHub counts are the tries.
 * @returns {string|null}
 */
function othersBusiness(run, newestPush, sha) {
	if (newestPush?.head_sha !== sha) return 'a newer push changed the branch';
	if (run.run_attempt > MAX_RERUNS) return `the run was already repeated ${MAX_RERUNS} times`;
	return null;
}

/**
 * Decides, and decides again after each wait: for the spacing between two tries
 * and for the pushes that are queued.
 * @param {object} attempt { run, prefix, workflow, decide, refusals }: the ended
 *   attempt, and decide(runs), its plan beside the newest runs.
 * @param {{read: Function, pause: Function}} io
 * @returns {Promise<object>} The plan to carry out now.
 */
async function planInTurn({ run, prefix, workflow, decide, refusals }, { read, pause }) {
	let runs = newestRuns(prefix, workflow, run.head_branch, read);
	let plan = decide(runs);
	const again =
		workflow === CI
			? plan.jobs.some((job) => refusals.get(job.name)?.size > 1)
			: run.run_attempt > 1;
	const spacing = again ? SPACING_POLLS : 0;
	const isQueued = () => runs.some((one) => one.id !== run.id && QUEUED.has(one.status));
	for (let poll = 0; plan.kind !== 'none' && (poll < spacing || isQueued()); poll += 1) {
		await pause();
		runs = newestRuns(prefix, workflow, run.head_branch, read);
		plan = decide(runs);
	}
	return plan;
}

/** Refuses a name or an id that could reach another endpoint. */
function requireTarget(repository, runId) {
	if (!/^[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+$/.test(repository || ''))
		throw new Error('Invalid repository.');
	if (!/^[1-9][0-9]{0,19}$/.test(runId || '')) throw new Error('Invalid run id.');
}

/**
 * Reads the run, decides and asks GitHub for the re-run.
 * @param {{repository: string, runId: string, workflow?: string, sha?: string}} target
 *   sha is the commit of the complete run this wait belongs to.
 * @param {{read: (endpoint: string) => object, post: (endpoint: string, fields?: object) => void,
 *   summary: (text: string) => void, pause: () => Promise<void>}} io
 * @param {Map<string, Set<string>>} [refusals] What the earlier attempts told.
 * @returns {Promise<string>} The kind of re-run asked for.
 */
async function rerunUnstarted({ repository, runId, workflow = CI, sha }, io, refusals = new Map()) {
	requireTarget(repository, runId);
	const { read, post, summary } = io;
	const prefix = `/repos/${repository}`;
	const run = read(`${prefix}/actions/runs/${runId}`);
	const jobs = jobsOf(prefix, runId, read);
	const decide = (runs) => {
		if (workflow !== CI) {
			const stop = othersBusiness(run, newestRuns(prefix, CI, run.head_branch, read)[0], sha);
			if (stop) return { kind: 'none', reason: stop, jobs: [], left: [] };
		}
		return planRerun(
			run,
			workflow === CI ? [] : runs,
			jobs,
			(job) =>
				read(`${prefix}/check-runs/${job.id}/annotations`).map((annotation) => annotation.message),
			refusals
		);
	};
	const plan = await planInTurn({ run, prefix, workflow, decide, refusals }, io);
	summary(describe(run, plan));
	if (plan.kind === 'failed-jobs') post(`${prefix}/actions/runs/${runId}/rerun-failed-jobs`);
	if (plan.kind === 'job') post(`${prefix}/actions/jobs/${plan.jobs[0].id}/rerun`);
	return plan.kind;
}

/**
 * Waits for an attempt of a run to end: the complete run of CI, or the newest
 * run on its branch of a workflow that not every push starts.
 * @param {{repository: string, branch: string, runId: string, workflow: string,
 *   judged: object|null}} target judged is the run as last looked at, null for none.
 * @param {{read: (endpoint: string) => object, pause: () => Promise<void>}} io
 * @returns {Promise<object|null>} The run, or null when there is none.
 */
async function completedRun({ repository, branch, runId, workflow, judged }, { read, pause }) {
	const prefix = `/repos/${repository}`;
	for (let poll = 0; ; poll += 1) {
		const run =
			workflow === CI
				? read(`${prefix}/actions/runs/${runId}`)
				: newestRuns(prefix, workflow, branch, read)[0];
		const isJudged = run?.id === judged?.id && run?.run_attempt === judged?.run_attempt;
		if (run?.status === 'completed' && !isJudged) return run;
		if (!run && poll >= APPEAR_POLLS) return null;
		await pause();
	}
}

/**
 * Follows one workflow's run: judges it once it ended, and asks for the next
 * attempt while only missing machines keep it red.
 * @param {{repository: string, runId: string, sha: string, branch: string, workflow?: string}} target
 * @param {{read: (endpoint: string) => object, post: (endpoint: string, fields?: object) => void,
 *   summary: (text: string) => void, sleep: () => Promise<void>}} io
 * @returns {Promise<number>} How many times it was run again.
 */
async function followRun({ repository, runId, sha, branch, workflow = CI }, io) {
	let polls = 0;
	const pause = async () => {
		if (++polls > WAIT_POLLS) throw new Error(`The run of ${workflow} did not end in time.`);
		await io.sleep();
	};
	const refusals = new Map();
	let judged = null;
	for (let count = 0; ; count += 1) {
		const run = await completedRun(
			{ repository, branch, runId, workflow, judged },
			{ read: io.read, pause }
		);
		if (run === null) {
			io.summary(`${workflow}: no run to follow.\n`);
			return count;
		}
		judged = run;
		const target = { repository, runId: String(run.id), workflow, sha };
		if ((await rerunUnstarted(target, { ...io, pause }, refusals)) === 'none') return count;
	}
}

/**
 * Follows a complete run of CI and the workflows beside it; one that fails to be
 * read leaves the others followed.
 * @param {{repository: string, runId: string}} target
 */
async function followAll({ repository, runId }, io) {
	requireTarget(repository, runId);
	const { head_sha: sha, head_branch: branch } = io.read(
		`/repos/${repository}/actions/runs/${runId}`
	);
	const ended = await Promise.allSettled(
		FOLLOWED.map((workflow) => followRun({ repository, runId, sha, branch, workflow }, io))
	);
	const errors = ended.filter((end) => end.status === 'rejected').map((end) => end.reason);
	if (errors.length > 0) throw new AggregateError(errors, 'A followed workflow failed.');
}

module.exports = { FOLLOWED, rerunUnstarted, followRun, followAll };

if (require.main === module)
	followAll(
		{ repository: process.env.GITHUB_REPOSITORY, runId: process.env.RUN_ID },
		{
			read: readGitHubApi,
			post: (endpoint, fields = {}) => {
				const values = Object.entries(fields).flatMap(([key, value]) => ['-f', `${key}=${value}`]);
				execFileSync('gh', ['api', '--method', 'POST', endpoint, ...values], { stdio: 'inherit' });
			},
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
