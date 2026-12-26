// tools/test/fixtures/common-unit-run.cjs

/**
 * ==============================================================================
 * MODULE: Planted Common Unit Run
 * DESCRIPTION:
 * One run of the Common verdict as the GitHub API lists it: its jobs, its plan
 * and its environment, narrowed to one check of the real inventory.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { createPlan } = require('../../ci/scope/js-feature-matrix.cjs');
const CommonScope = require('../../ci/scope/common-scope.cjs');
const { loadInventory } = require('../lib/js-feature-inventory.cjs');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const HEAD = 'a'.repeat(40);
const UNIT = 'Common / Unit tests (Menus)';
const WRITER = 'Run shared validation suite';
const OTHER_WRITER = 'Run shared integration suite';

const step = (name, more = {}) => ({
	name,
	number: 2,
	status: 'completed',
	conclusion: 'success',
	...more
});
const job = (name, more = {}) => ({
	id: name === UNIT ? 1 : 2,
	name,
	run_id: 5,
	head_sha: HEAD,
	run_attempt: 2,
	status: 'completed',
	conclusion: 'success',
	steps: [step(name === UNIT ? WRITER : OTHER_WRITER)],
	...more
});
/** The whole inventory's run: one narrowed check, its jobs served by a planted API. */
function plantedRun() {
	const inventory = loadInventory(REPO_ROOT);
	const context = { source: HEAD, ref: 'refs/heads/dev' };
	const plan = createPlan(inventory, context);
	const features = Object.values(plan.metadata).map(({ feature }) => feature);
	const receipt = inventory.checks.find((check) => check.feature === CommonScope.RECEIPT_FEATURE);
	const scope = {
		mode: 'scoped',
		lots: Object.fromEntries(features.map((feature) => [feature, []]))
	};
	scope.lots[receipt.feature] = [receipt.id];
	const env = {
		COMMON_PREDECESSOR_RESULT: 'success',
		COMMON_PLAN: JSON.stringify(plan),
		COMMON_SCOPE: JSON.stringify(scope),
		GITHUB_ACTIONS: 'true',
		GITHUB_REPOSITORY: 'adrienm7/ergopti',
		GITHUB_REPOSITORY_ID: '9',
		GITHUB_SHA: HEAD,
		GITHUB_REF: context.ref,
		GITHUB_RUN_ID: '5',
		GITHUB_RUN_ATTEMPT: '2',
		GITHUB_EVENT_NAME: 'push',
		GITHUB_WORKFLOW: 'CI'
	};
	const lots = Object.entries(plan.metadata).map(([lot, row], i) => {
		const integration = row.feature.startsWith('integration-');
		return job(`Common / ${integration ? 'Integration' : 'Unit'} tests (${lot})`, {
			id: i + 1,
			steps: [step(integration ? OTHER_WRITER : WRITER)]
		});
	});
	const run = {
		id: 5,
		run_attempt: 2,
		workflow_id: 3,
		head_sha: HEAD,
		head_branch: 'dev',
		event: 'push',
		repository: { full_name: env.GITHUB_REPOSITORY, id: 9 },
		head_repository: { full_name: env.GITHUB_REPOSITORY, id: 9 }
	};
	const prefix = `/repos/${env.GITHUB_REPOSITORY}/actions`;
	const reads = [];
	const api =
		(list, current = () => run) =>
		async (endpoint) => {
			reads.push(endpoint);
			if (endpoint === `${prefix}/runs/5`) return current();
			if (endpoint === `${prefix}/workflows/3`) return WORKFLOW;
			assert.match(endpoint, new RegExp(`^${prefix}/runs/5/jobs\\?filter=all&`));
			const listed = list();
			return { total_count: listed.length, jobs: listed };
		};
	return { inventory, env, lots, run, api, reads, receipt };
}

// The workflow the admission takes the run from.
const WORKFLOW = { id: 3, path: rel('github.workflows', 'ci.yml'), name: 'CI' };

/** The rows of one feature's journal, as the run of its single selected check writes it. */
function journalRows(inventory, check, env) {
	const identity = {
		ordinal: 1,
		check_id: check.id,
		global_ordinal: check.ordinal,
		name: check.name
	};
	const rows = [
		{
			type: 'suite',
			platform: 'linux',
			schema_version: 1,
			suite: 'js',
			mode: 'feature',
			feature: check.feature,
			planned_count: 1,
			jobs: 1,
			inventory_sha256: inventory.digest,
			ci_source_sha: env.GITHUB_SHA,
			ci_run_id: env.GITHUB_RUN_ID,
			ci_run_attempt: env.GITHUB_RUN_ATTEMPT
		},
		{ type: 'start', ...identity },
		{
			type: 'result',
			...identity,
			reproduce: check.repro,
			status: 'PASS',
			exit_code: 0,
			signal: null,
			error_code: null,
			duration_ms: 2
		},
		{
			type: 'complete',
			executed_count: 1,
			passed: 1,
			failed: 0,
			child_duration_ms: 2,
			duration_ms: 3
		}
	];
	return rows;
}

module.exports = { journalRows, HEAD, WORKFLOW, UNIT, WRITER, OTHER_WRITER, step, job, plantedRun };
