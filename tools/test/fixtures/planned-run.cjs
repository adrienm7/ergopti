// tools/test/fixtures/planned-run.cjs

/**
 * ==============================================================================
 * MODULE: A Planned CI Run
 * DESCRIPTION:
 * Plans one run of CI on the real repository against past runs of dev the test
 * writes, and hands back what each part of it executes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const Impact = require('../../ci/scope/change-impact.cjs');
const PartPlan = require('../../ci/scope/part-plan.cjs');
const CommonLots = require('../../ci/scope/common-lots.cjs');
const UnitScope = require('../../ci/scope/unit-scope.cjs');
const Verify = require('../verify-change.cjs');

const ROOT = require('../../lib/repo-paths.cjs').REPO_ROOT;
const DEV = 'refs/heads/dev';

/** Every tracked file, which the plans below read as the repository. */
const tracked = execFileSync('git', ['ls-files', '-z'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 1 << 28
})
	.split('\0')
	.filter(Boolean);
const PARTS = PartPlan.runParts(CommonLots.lotsOf(DEV));
const sha = (letter) => letter.repeat(40);

/** What the repository says of a set of files, asked once: the tree does not move here. */
const answered = new Map();
const readPorts = Impact.repositoryPortsReader();
function portsOf(files) {
	const key = files.join('\n');
	if (!answered.has(key)) answered.set(key, readPorts(files));
	return answered.get(key);
}

/**
 * Plans one dev push against past runs, newest first: each names its head and
 * the conclusion of the parts it settled ("*" for every other part).
 * `more` changes the run itself: that of a branch, below.
 */
function plan(runs, changes, more = {}) {
	const listing = runs.map(({ head, conclusion = 'failure', event = 'push' }, index) => ({
		id: runs.length - index,
		head_sha: sha(head),
		conclusion,
		event
	}));
	const jobsOf = ({ jobs }) =>
		Object.entries(PARTS)
			.map(([part, { proof }]) => ({ name: proof, conclusion: jobs[part] ?? jobs['*'] }))
			.filter((job) => job.conclusion)
			.concat(jobs.extra || []);
	const values = {};
	let summary = '';
	Impact.main(
		{
			CI_LANE_WINDOWS: 'true',
			CI_LANE_MACOS: 'true',
			CI_LANE_LINUX: 'true',
			GITHUB_REPOSITORY: 'adrienm7/ergopti',
			CI_EVENT: 'push',
			CI_REF: DEV,
			CI_RELEASE: 'false',
			...more
		},
		{
			output: (text) => {
				const line = text.trimEnd();
				values[line.slice(0, line.indexOf('='))] = line.slice(line.indexOf('=') + 1);
			},
			summary: (text) => (summary += text),
			log: () => {},
			readApi: (endpoint) => {
				if (endpoint.includes('/workflows/ci.yml/runs?')) return { workflow_runs: listing };
				const [, id, page] = endpoint.match(/\/runs\/(\d+)\/jobs.*&page=(\d+)$/);
				const jobs = jobsOf(runs[runs.length - Number(id)]);
				return { total_count: jobs.length, jobs: page === '1' ? jobs : [] };
			},
			repo: {
				forkPoint: (name) => (assert.equal(name, 'dev'), sha('f')),
				changedSince: (base) => changes[base[0]] ?? null,
				repositoryPorts: portsOf,
				unitScope: (lane, record) =>
					UnitScope.unitScope(lane, record, (files) => Verify.driverTestScope(files, null)),
				commonChecks: (record) => Verify.changeCheckIds(record.files.map(({ file }) => file))
			}
		}
	);
	const lanes = Object.fromEntries(
		Impact.LANES.filter((lane) => values['lane_' + lane] === 'true').map((lane) => [
			lane,
			{ tail: values['tail_' + lane] === 'true', ...JSON.parse(values['unit_scope_' + lane]) }
		])
	);
	const common = JSON.parse(values.common_scope);
	return { values, summary, lanes, common, site: values.common_site === 'true' };
}
/** The first tracked file of a kind. */
const first = (pattern) => {
	const file = tracked.find((candidate) => pattern.test(candidate));
	assert.ok(file, 'the repository holds a file for ' + pattern);
	return file;
};

module.exports = { DEV, PARTS, first, plan, sha, tracked };
