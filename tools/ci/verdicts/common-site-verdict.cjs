// tools/ci/verdicts/common-site-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Common Site Chain Verdict
 * DESCRIPTION:
 * Admits the result of Common's site chain against the plan validate
 * persisted: every site job successful when the plan ran the chain, every one
 * skipped when it did not, and the checks Common ran the ones it selected. A chain skipped without the plan's word, or a plan
 * that skipped it while a job still ran or failed, fails the Common verdict.
 *
 * FEATURES & RATIONALE:
 * 1. The persisted plan is the authority, not the workflow input alone: the
 *    input must agree with it, and publication-plan validates that only a
 *    narrowed run skips the chain.
 * 2. The site receipts themselves stay with site-verdict.cjs, which runs
 *    after this check whenever the chain ran.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { SITE_CHAIN_JOBS } = require('../scope/change-impact.cjs');
const PublicationPlan = require('../release/publication-plan.cjs');
const CommonScope = require('../scope/common-scope.cjs');

// The stages every run has, which start beside the site chain.
const TESTS = Object.freeze({ 'shared-validation': 'Unit', 'common-integration': 'Integration' });

/**
 * Checks the site chain's job results against the persisted plan.
 * @param {object} record A read publication plan record.
 * @param {object} env GITHUB_SHA, GITHUB_RUN_ID, CI_SITE, COMMON_SCOPE and NEEDS (the
 *   verdict's needs context as JSON).
 * @returns {string} The admitted decision, for the log.
 */
function verdict(record, env) {
	PublicationPlan.validate(record);
	assert.equal(record.context.source_sha, env.GITHUB_SHA, 'The plan belongs to another source.');
	assert.equal(record.context.run_id, env.GITHUB_RUN_ID, 'The plan belongs to another run.');
	const site = record.plan.common_site;
	assert.equal(env.CI_SITE, site, 'The site chain input differs from the persisted plan.');
	assert.equal(
		CommonScope.summary(JSON.parse(env.COMMON_SCOPE)),
		record.plan.common_checks,
		'The Common checks received differ from the persisted plan.'
	);
	const needs = JSON.parse(env.NEEDS);
	for (const [job, stage] of Object.entries(TESTS))
		assert.equal(needs[job]?.result, 'success', stage + ' tests did not succeed.');
	const expected = site === 'true' ? 'success' : 'skipped';
	for (const job of SITE_CHAIN_JOBS)
		assert.equal(
			needs[job]?.result,
			expected,
			'Site chain job ' + job + ' is ' + needs[job]?.result + ', the plan expects ' + expected + '.'
		);
	return site === 'true'
		? 'Site chain ran: every site job succeeded.'
		: 'Site chain skipped by the persisted plan: no changed file reaches a site page' +
				(record.plan.site_source_run
					? '; the deployment reuses the site run ' + record.plan.site_source_run + ' tested.'
					: '.');
}

if (require.main === module) {
	try {
		const [file, ...rest] = process.argv.slice(2);
		if (!file || rest.length > 0)
			throw new Error(
				`Usage: node ${require('node:path').relative(require('../../lib/repo-paths.cjs').REPO_ROOT, __filename)} <publication-plan.json>`
			);
		console.log(verdict(PublicationPlan.read(file), process.env));
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = { verdict };
