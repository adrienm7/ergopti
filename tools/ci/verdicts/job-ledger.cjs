// tools/ci/verdicts/job-ledger.cjs

/**
 * ==============================================================================
 * MODULE: CI Job Ledger
 * DESCRIPTION:
 * For each part of a dev run that the planner can leave out (a Unit row, a
 * lane's tail, a Common lot, the site chain), the newest run that proved it
 * green and the newest red since. The planner counts a part's changes from its
 * own proof, so one red job no longer makes every other job run again.
 *
 * FEATURES & RATIONALE:
 * 1. A red is carried until a run proves its part green, whatever the newer
 *    pushes change: the part runs again, whole, and the plan names the red.
 *    Failed, canceled and timed out all count as red; a job that never ran
 *    says nothing.
 * 2. Manual runs of dev count too: a red a complete run finds is
 *    carried by the next push, and its greens need no second run.
 * 3. A run a newer push replaced while it waited has no job, so it changes no
 *    entry: its files still count from the older proof.
 * ==============================================================================
 */

'use strict';

const REPOSITORY_PATTERN = /^[A-Za-z0-9][A-Za-z0-9_.-]*\/[A-Za-z0-9][A-Za-z0-9_.-]*$/;
const SHA_PATTERN = /^[a-f0-9]{40}$/;
// A dev run older than this many is too far back to be a useful proof.
const RUN_WINDOW = 30;
// Runs whose jobs are read together: the newest ones mostly answer for every part.
const READ_AHEAD = 10;
const PROVING_EVENTS = Object.freeze(['push', 'workflow_dispatch']);
const RED = Object.freeze(['failure', 'cancelled', 'timed_out', 'startup_failure']);

/**
 * Reads the job lists of several runs, every page of each.
 * @param {string[]} listings Job listing endpoint of each run.
 * @param {(endpoints: string[]) => object[]} readApis Several reads at once.
 * @returns {object[][]} The jobs of each run, in the order of the listings.
 */
function readJobs(listings, readApis) {
	const { API_PAGE_SIZE } = require('../runner/github-api-page.cjs');
	const pageOf = (endpoint, page) => endpoint + '&per_page=' + API_PAGE_SIZE + '&page=' + page;
	const read = (endpoints) => {
		const answers = readApis(endpoints);
		for (const answer of answers)
			if (!answer || !Array.isArray(answer.jobs) || typeof answer.total_count !== 'number')
				throw new Error('The CI job listing is malformed.');
		return answers;
	};
	const jobs = listings.map(() => []);
	const rest = [];
	read(listings.map((endpoint) => pageOf(endpoint, 1))).forEach((answer, index) => {
		jobs[index].push(...answer.jobs);
		for (let page = 2; page <= Math.ceil(answer.total_count / API_PAGE_SIZE); page += 1)
			rest.push({ index, endpoint: pageOf(listings[index], page) });
	});
	read(rest.map((entry) => entry.endpoint)).forEach((answer, at) =>
		jobs[rest[at].index].push(...answer.jobs)
	);
	return jobs;
}

/**
 * Reads the ledger of the last dev runs.
 * @param {string} repository owner/name.
 * @param {Record<string, {proof: string, red: (name: string) => boolean}>} parts
 *   Each part's proof (the exact name of the job whose success proves it) and
 *   the jobs whose failure makes it red.
 * @param {object} io
 * @param {(endpoint: string) => object} io.readApi Parsed GitHub API read.
 * @param {(endpoints: string[]) => object[]} [io.readApis] Several reads at once.
 * @param {(sha: string) => boolean} io.descends Whether HEAD descends from a commit.
 * @returns {Record<string, {base: string|null, run: string,
 *   red: {run: string, sha: string, job: string, jobs: string[], conclusion: string}|null}>}
 *   red.job is the first of red.jobs, every red job of the part in that run.
 */
function readLedger(repository, parts, { readApi, readApis, descends }) {
	const readMany = readApis || ((endpoints) => endpoints.map(readApi));
	if (!REPOSITORY_PATTERN.test(repository)) throw new Error('Invalid repository: ' + repository);
	const prefix = '/repos/' + repository + '/actions';
	const listing = readApi(
		prefix + '/workflows/ci.yml/runs?branch=dev&status=completed&per_page=' + RUN_WINDOW
	);
	if (!listing || !Array.isArray(listing.workflow_runs))
		throw new Error('The CI run listing is malformed.');
	if (listing.workflow_runs.some((run) => !SHA_PATTERN.test(run.head_sha)))
		throw new Error('A dev run has no valid head SHA.');
	const ledger = Object.fromEntries(
		Object.keys(parts).map((part) => [part, { base: null, run: '', red: null }])
	);
	const candidates = listing.workflow_runs.filter(
		(run) =>
			run.conclusion !== 'cancelled' &&
			(run.event === undefined || PROVING_EVENTS.includes(run.event))
	);
	const open = () => Object.keys(parts).filter((part) => ledger[part].base === null);
	for (let at = 0; at < candidates.length && open().length > 0; at += READ_AHEAD) {
		const ahead = candidates.slice(at, at + READ_AHEAD).filter((run) => descends(run.head_sha));
		const lists = readJobs(
			ahead.map((run) => prefix + '/runs/' + run.id + '/jobs?filter=latest'),
			readMany
		);
		// Newest first: a part keeps the first run that proves it, and the newest
		// red met before that proof.
		ahead.forEach((run, index) => {
			for (const part of open()) {
				const { proof, red } = parts[part];
				const entry = ledger[part];
				if (entry.red === null) {
					const failed = lists[index].filter(
						(candidate) => RED.includes(candidate.conclusion) && red(candidate.name)
					);
					if (failed.length > 0)
						entry.red = {
							run: String(run.id),
							sha: run.head_sha,
							job: failed[0].name,
							jobs: failed.map((job) => job.name),
							conclusion: failed[0].conclusion
						};
				}
				if (lists[index].some((job) => job.name === proof && job.conclusion === 'success')) {
					entry.base = run.head_sha;
					entry.run = String(run.id);
				}
			}
		});
	}
	return ledger;
}

module.exports = { REPOSITORY_PATTERN, SHA_PATTERN, readJobs, readLedger };
