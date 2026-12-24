// tools/ci/dev-site-publication.cjs

/**
 * ==============================================================================
 * MODULE: Publication of the Site a dev Run Tested
 * DESCRIPTION:
 * Starts Deploy site for a finished CI run of dev whose site jobs passed, and
 * tells whether that publication is still going. rerun-unstarted.cjs, which
 * follows each run of dev, calls both.
 *
 * FEATURES & RATIONALE:
 * 1. dev publishes itself, with its own workflow and tools. GitHub reads a
 *    workflow_run workflow from main alone, and main moves only with a release:
 *    its older tool could not read dev's tree, and ergopti.fr/dev stood still
 *    from 18 to 24 December 2026.
 * 2. This only looks at the names and results of the site jobs. What may be
 *    published stays the admission's decision (site-deploy-admission.cjs).
 * 3. A job copied into a later attempt keeps its end time, so a site already
 *    sent is recognized and not sent again.
 * 4. Until main has a release with dev out of its workflow_run branches, its
 *    old workflow still starts for dev and ends red: it is cancelled.
 * ==============================================================================
 */

'use strict';

const { SITE_CHAIN_JOB_NAMES, SITE_TEST_JOBS } = require('./site-deploy-admission.cjs');

// The workflow that publishes a tested site.
const DEPLOY = 'deploy-site.yml';
// GitHub starts it within seconds of its dispatch: past this, there is none.
const APPEAR_POLLS = 2;
// Enough to see every publication asked for since a run ended.
const RECENT_DEPLOYMENTS = 30;

/**
 * The site jobs of a run whose site may be published, or null: every one
 * passed, or the plan skipped them all and names the green run to publish.
 * @param {object[]} jobs Jobs of its latest attempt.
 * @returns {object[]|null}
 */
function publishableSiteJobs(jobs) {
	const site = jobs.filter(({ name }) =>
		SITE_CHAIN_JOB_NAMES.some((stage) => name === stage || name.startsWith(`${stage} (`))
	);
	const isWhole = SITE_TEST_JOBS.every((name) => site.some((job) => job.name === name));
	const allEnded = (conclusion) => site.every((job) => job.conclusion === conclusion);
	const isPublishable =
		site.length > 0 && (allEnded('skipped') || (isWhole && allEnded('success')));
	return isPublishable ? site : null;
}

/** When the last of some jobs ended, in milliseconds. */
function lastEnd(jobs) {
	const ended = Math.max(...jobs.map((job) => Date.parse(job.completed_at)));
	if (!Number.isFinite(ended)) throw new Error('A job of the ended run has no end time.');
	return ended;
}

/** The publications GitHub created since some jobs ended. */
function deploymentsSince(prefix, jobs, read) {
	const ended = lastEnd(jobs);
	return read(
		`${prefix}/actions/workflows/${DEPLOY}/runs?per_page=${RECENT_DEPLOYMENTS}`
	).workflow_runs.filter((one) => Date.parse(one.created_at) >= ended);
}

/**
 * Whether the site of an ended attempt may still be on its way out. A Deploy
 * site run names no CI run in the API, so every one created since counts.
 * @param {string} prefix API prefix of the repository.
 * @param {object[]} jobs Jobs of the ended attempt.
 * @param {number} poll Polls already waited.
 * @param {(endpoint: string) => object} read
 * @returns {boolean}
 */
function isPublishing(prefix, jobs, poll, read) {
	const since = deploymentsSince(prefix, jobs, read);
	return since.length === 0 ? poll < APPEAR_POLLS : since.some((one) => one.status !== 'completed');
}

/**
 * Publishes the site of a finished dev run, unless it was already sent.
 * @param {{prefix: string, run: object, jobs: object[], sent: number|null}} attempt
 *   sent is what this returned for the attempt before.
 * @param {{read: Function, post: Function, summary: Function}} io
 * @returns {number|null} The end of the site jobs now sent, to pass as sent.
 */
function publishDevSite({ prefix, run, jobs, sent }, { read, post, summary }) {
	const site = publishableSiteJobs(jobs);
	if (site === null) {
		summary(`Run ${run.id} has no site to publish: its site jobs did not all pass.\n`);
		return sent;
	}
	const end = lastEnd(site);
	if (end === sent) return sent;
	post(`${prefix}/actions/workflows/${DEPLOY}/dispatches`, {
		ref: run.head_branch,
		'inputs[run_id]': String(run.id)
	});
	summary(`${DEPLOY} publishes the site run ${run.id} tested.\n`);
	const outdated = deploymentsSince(prefix, jobs, read).filter(
		(one) => one.event === 'workflow_run' && one.status !== 'completed'
	);
	for (const one of outdated) {
		try {
			post(`${prefix}/actions/runs/${one.id}/cancel`);
		} catch (error) {
			// It ended in between: its red says nothing, and the site is on its way.
			summary(`main's own ${DEPLOY} run ${one.id} could not be cancelled: ${error.message}\n`);
		}
	}
	return end;
}

module.exports = { DEPLOY, isPublishing, publishDevSite };
