// tools/ci/runner/phantom-jobs.cjs

/**
 * ==============================================================================
 * MODULE: Phantom Jobs Of A Run
 * DESCRIPTION:
 * Leaves out of a run's job listing the records of jobs that GitHub created
 * twice and started once.
 *
 * ROOT CAUSE ENCODED:
 * The dev run 52886478430 listed « Common / Install and launch (Site
 * accessibility judge) » twice: both records were created in the same second,
 * one ran and passed, the other stayed queued without a runner. A listing gives
 * the queued record the steps of its twin; read alone, it has none. Every Common
 * job was green, and the Verdict refused the run for a duplicate job, which
 * would have held back the prerelease.
 * ==============================================================================
 */

'use strict';

const { isDeepStrictEqual } = require('node:util');

/** Whether a record is the one of a job no machine ever took. */
function neverStarted(job) {
	return (
		job.status === 'queued' &&
		job.conclusion === null &&
		job.completed_at === null &&
		job.runner_id === null
	);
}

/** Whether `other` has ended, was created with `job`, and holds every step `job` shows. */
function endedTwin(job, other) {
	return (
		other.status === 'completed' &&
		typeof job.created_at === 'string' &&
		['name', 'run_id', 'run_attempt', 'head_sha', 'created_at'].every(
			(field) => job[field] === other[field]
		) &&
		(isDeepStrictEqual(job.steps, []) || isDeepStrictEqual(job.steps, other.steps))
	);
}

/**
 * Removes a record that never started when its twin ended. The twin's own result
 * is judged by the caller, so a failed twin still fails; two records that both
 * ran, or a queued one without an ended twin, stay for the caller to refuse.
 * @param {object[]} jobs Job records of one run, as the GitHub API lists them.
 * @returns {object[]} The records of the jobs that count.
 */
function withoutPhantomJobs(jobs) {
	return jobs.filter((job) => !(neverStarted(job) && jobs.some((other) => endedTwin(job, other))));
}

module.exports = { withoutPhantomJobs };
