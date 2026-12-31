// tools/ci/scope/branch-run.cjs

/**
 * ==============================================================================
 * MODULE: CI Run of a Branch
 * DESCRIPTION:
 * What a run beside dev compares its files with, and what dev has red while it
 * runs. A pull request and a branch count every part's changes from one commit,
 * where a dev push counts each part from its own proof (job-ledger.cjs).
 * ==============================================================================
 */

'use strict';

const Ledger = require('../verdicts/job-ledger.cjs');
const PartPlan = require('./part-plan.cjs');

const { SHA_PATTERN } = Ledger;

/** The one commit a pull request or a branch run counts every part's changes from. */
function comparedWith(env, repo) {
	if (env.CI_EVENT === 'pull_request') {
		if (!SHA_PATTERN.test(env.CI_PR_BASE || '')) throw new Error('Invalid pull request base.');
		return env.CI_PR_BASE;
	}
	if (env.CI_REF === 'refs/heads/' + env.CI_BASE_BRANCH)
		throw new Error('A branch is not compared with itself: ' + env.CI_BASE_BRANCH);
	return repo.forkPoint(env.CI_BASE_BRANCH);
}

/**
 * What the newest runs of dev left red, for a branch run: it decides nothing,
 * and tells the branch which reds may not be its own.
 * @returns {{jobs: string[], run: string, runs: boolean, held: boolean}[]} runs:
 *   whether the branch runs that part; held: whether it holds the commit dev was red at.
 */
function redsOfDev(env, io, repo, parts, plan) {
	const ledger = Ledger.readLedger(env.GITHUB_REPOSITORY, parts, {
		readApi: io.readApi,
		readApis: io.readApis,
		descends: () => true
	});
	return Object.keys(parts)
		.filter((part) => ledger[part].red !== null)
		.map((part) => {
			const { jobs, run, sha } = ledger[part].red;
			return {
				jobs,
				run,
				runs: PartPlan.partRuns(part, plan),
				held: repo.changedSince(sha) !== null
			};
		});
}

module.exports = { comparedWith, redsOfDev };
