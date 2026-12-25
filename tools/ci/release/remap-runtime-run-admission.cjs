// tools/ci/release/remap-runtime-run-admission.cjs

/**
 * ==============================================================================
 * MODULE: Remap Runtime Build Admission
 * DESCRIPTION:
 * Decides whether a « Remap runtime build » run proved the artifact that
 * publish-remap-runtime.yml is about to publish, from its jobs by name.
 *
 * FEATURES & RATIONALE:
 * 1. Not the run's own conclusion: GitHub often has no Apple silicon Mac of
 *    macOS 26 and cancels that install unstarted. Whether a run with a forgiven,
 *    cancelled job ends in « success » is not documented, so nothing rests on it.
 * 2. Every proof is named: the artifact, the header tests, the install on each
 *    required Mac and the verdict of the optional one, which is red when that
 *    install ran and failed. A missing, skipped or repeated name refuses.
 * 3. Nothing else may be red: any other job that did not succeed refuses,
 *    except the two that carry the optional install.
 *
 * USAGE (publish-remap-runtime.yml):
 *   GITHUB_REPOSITORY=<owner/repo> RUN_ID=<id> node <this file>
 *   prints the run's commit once the run is admitted.
 * ==============================================================================
 */

'use strict';

const { rel } = require('../../lib/repo-paths.cjs');
const { API_PAGE_SIZE } = require('../runner/github-api-page.cjs');
const { readGitHubApi } = require('../runner/github-api-read.cjs');

const WORKFLOW = rel('github.workflows', 'remap-runtime-build.yml');
/** The job names that must each appear once and have succeeded. */
const REQUIRED = Object.freeze([
	'HS-274 tests against the pinned Karabiner-Elements headers',
	'Owned runtime artifact (signed, reproducible)',
	'Owned runtime first install with sudo (macos-15)',
	'Owned runtime first install with sudo (macos-15-intel)',
	'Owned runtime first install with sudo (macos-26-intel)',
	'Verdict (first install on macos-26, Apple silicon)'
]);
/** The optional install and the job that shows it was not proven. */
const FORGIVEN = Object.freeze([
	'Owned runtime first install with sudo (macos-26, Apple silicon)',
	'Verdict (Not proven on macos-26, Apple silicon)'
]);

/**
 * Judges a run and its jobs.
 * @param {{path: string, event: string, status: string, head_sha: string}} run
 * @param {{name: string, conclusion: string|null}[]} jobs Jobs of its latest attempt.
 * @returns {string[]} Why it proves nothing; empty when it is admitted.
 */
function refusals(run, jobs) {
	const found = [];
	if (run.path !== WORKFLOW) found.push(`it is ${run.path}, not the remap runtime build`);
	if (run.event !== 'workflow_dispatch')
		found.push(`it was started by ${run.event}; only a dispatch builds the artifact`);
	if (run.status !== 'completed') found.push(`it is ${run.status}, not completed`);
	if (!/^[0-9a-f]{40}$/.test(run.head_sha)) found.push('it names no commit');
	for (const name of REQUIRED) {
		const named = jobs.filter((job) => job.name === name);
		if (named.length !== 1) found.push(`${named.length} job(s) are named « ${name} », not one`);
		else if (named[0].conclusion !== 'success')
			found.push(`« ${name} » ended ${named[0].conclusion}, not success`);
	}
	for (const job of jobs)
		if (
			!REQUIRED.includes(job.name) &&
			!FORGIVEN.includes(job.name) &&
			!['success', 'skipped'].includes(job.conclusion)
		)
			found.push(`« ${job.name} » ended ${job.conclusion}`);
	return found;
}

/** Reads every job of the run's latest attempt. */
function readJobs(repository, id) {
	const jobs = [];
	for (let page = 1; ; page += 1) {
		const answer = readGitHubApi(
			`repos/${repository}/actions/runs/${id}/jobs?filter=latest&per_page=${API_PAGE_SIZE}&page=${page}`
		);
		jobs.push(...answer.jobs);
		if (answer.jobs.length < API_PAGE_SIZE) return jobs;
	}
}

function main() {
	const { GITHUB_REPOSITORY: repository = '', RUN_ID: id = '' } = process.env;
	if (!/^[1-9][0-9]{0,19}$/.test(id) || !/^[\w.-]+\/[\w.-]+$/.test(repository)) {
		console.error(`::error::RUN_ID '${id}' or GITHUB_REPOSITORY '${repository}' is not valid.`);
		process.exit(1);
	}
	const run = readGitHubApi(`repos/${repository}/actions/runs/${id}`);
	const found = refusals(run, readJobs(repository, id));
	for (const reason of found) console.error(`::error::Run ${id} is refused: ${reason}.`);
	if (found.length > 0) process.exit(1);
	console.log(run.head_sha);
}

if (require.main === module) main();

module.exports = { WORKFLOW, REQUIRED, FORGIVEN, refusals };
