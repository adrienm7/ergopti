// tools/test/test-common-site-verdict.cjs

/**
 * ==============================================================================
 * MODULE: Common Site Chain Verdict Tests
 * DESCRIPTION:
 * Proves that the Common verdict accepts a skipped site chain only when the
 * persisted plan skipped it, and a ran chain only when every site job passed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { create } = require('../ci/release/publication-plan.cjs');
const { verdict } = require('../ci/verdicts/common-site-verdict.cjs');
const { SITE_CHAIN_JOBS } = require('../ci/scope/change-impact.cjs');
const products = require('../lib/product/products.cjs');

let checks = 0;
const base = {
	GITHUB_REPOSITORY: 'adrienm7/ergopti',
	GITHUB_SHA: 'a'.repeat(40),
	GITHUB_RUN_ID: '42',
	GITHUB_RUN_ATTEMPT: '1',
	GITHUB_EVENT_NAME: 'push',
	GITHUB_REF: 'refs/heads/dev',
	CI_OS_SELECTION: 'all',
	CI_PLAN_RELEASE: 'false',
	CI_PLAN_CHANNEL: 'dev',
	CI_PLAN_LINUX_BUNDLE: `${products.name('app', 'asset_stem')}-linux.tar.gz`,
	CI_PLAN_LANE_WINDOWS: 'false',
	CI_PLAN_LANE_MACOS: 'false',
	CI_PLAN_LANE_LINUX: 'false',
	CI_PLAN_UNIT_ROWS_WINDOWS: 'full',
	CI_PLAN_UNIT_ROWS_MACOS: 'full',
	CI_PLAN_UNIT_ROWS_LINUX: 'full',
	CI_PLAN_TAIL_WINDOWS: 'false',
	CI_PLAN_TAIL_MACOS: 'false',
	CI_PLAN_TAIL_LINUX: 'false',
	CI_PLAN_COMMON_CHECKS: 'full',
	CI_PLAN_CARRIED_REDS: '',
	CI_PLAN_COMMON_SITE: 'true'
};
const skippedPlan = create({
	...base,
	CI_PLAN_COMMON_SITE: 'false',
	CI_PLAN_SITE_SOURCE_RUN: '41',
	CI_PLAN_SITE_SOURCE_SHA: 'b'.repeat(40)
});
const ranPlan = create(base);
const FULL_SCOPE = { mode: 'full', lots: {} };
const needs = (result) => ({
	'shared-validation': { result: 'success' },
	'common-integration': { result: 'success' },
	...Object.fromEntries(SITE_CHAIN_JOBS.map((job) => [job, { result }]))
});
const env = (site, results) => ({
	GITHUB_SHA: base.GITHUB_SHA,
	GITHUB_RUN_ID: base.GITHUB_RUN_ID,
	CI_SITE: site,
	COMMON_SCOPE: JSON.stringify(FULL_SCOPE),
	NEEDS: JSON.stringify(results)
});

// A docs-only push: the plan skipped the chain and every site job is skipped.
assert.match(verdict(skippedPlan, env('false', needs('skipped'))), /reuses the site run 41/);
checks++;
// A site change: the chain ran and every site job succeeded.
assert.match(verdict(ranPlan, env('true', needs('success'))), /every site job succeeded/);
checks++;
for (const [record, environment] of [
	// Skipped without the plan's word, or ran although the plan skipped it.
	[ranPlan, env('true', needs('skipped'))],
	[skippedPlan, env('false', needs('success'))],
	// One failed or cancelled site job.
	[ranPlan, env('true', { ...needs('success'), 'common-build': { result: 'failure' } })],
	[skippedPlan, env('false', { ...needs('skipped'), 'common-e2e': { result: 'cancelled' } })],
	// The workflow input disagrees with the persisted plan.
	[skippedPlan, env('true', needs('skipped'))],
	// A red Unit or Integration stage, a plan of another run or source.
	[ranPlan, env('true', { ...needs('success'), 'shared-validation': { result: 'failure' } })],
	[skippedPlan, env('false', { ...needs('skipped'), 'common-integration': { result: 'failure' } })],
	[skippedPlan, { ...env('false', needs('skipped')), GITHUB_RUN_ID: '43' }],
	[skippedPlan, { ...env('false', needs('skipped')), GITHUB_SHA: 'c'.repeat(40) }],
	// Common ran other checks than the plan selected.
	[
		ranPlan,
		{
			...env('true', needs('success')),
			COMMON_SCOPE: JSON.stringify({ mode: 'scoped', lots: { menus: [] } })
		}
	],
	// A missing site job.
	[ranPlan, env('true', { ...needs('success'), 'common-build': undefined })]
]) {
	assert.throws(() => verdict(record, environment));
	checks++;
}

console.log(`Common site chain verdict: ${checks} checks passed.`);
