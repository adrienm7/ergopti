// tools/test/lib/phone-push.cjs

/**
 * ==============================================================================
 * MODULE: A Dev Push And The Phone Keyboards
 * DESCRIPTION:
 * Plans a dev push against two past runs that are written here, for the tests that
 * hold when the job of a phone keyboard runs.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Impact = require('../../ci/scope/change-impact.cjs');
const { runParts } = require('../../ci/scope/part-plan.cjs');
const { lotsOf } = require('../../ci/scope/common-lots.cjs');

// The checkout does not change while a test plans its pushes.
const portsOf = Impact.repositoryPortsReader();

/**
 * What a dev push decides for the app, against two past runs: the older proved every part, the
 * newer one ended the app's job as told.
 * @param {string} job The job of the phone keyboard.
 * @param {string} conclusion How it ended.
 * @param {string[]} changed The files the push changes.
 * @returns {Record<string, string>} The outputs of the plan.
 */
function pushAfter(job, conclusion, changed) {
	const dev = 'refs/heads/dev';
	const heads = ['b', 'a'].map((letter) => letter.repeat(40));
	const proofs = Object.values(runParts(lotsOf(dev))).map(({ proof }) => proof);
	const jobs = {
		2: [{ name: job, conclusion }],
		1: proofs.map((name) => ({ name, conclusion: 'success' }))
	};
	const values = {};
	Impact.main(
		{
			...Object.fromEntries(Impact.LANES.map((lane) => [`CI_LANE_${lane.toUpperCase()}`, 'true'])),
			GITHUB_REPOSITORY: 'owner/name',
			CI_EVENT: 'push',
			CI_REF: dev,
			CI_RELEASE: 'false'
		},
		{
			output: (line) => {
				const [, name, value] = /^(\w+)=(.*)\n$/.exec(line);
				values[name] = value;
			},
			summary: () => {},
			log: () => {},
			readApi: (endpoint) => {
				const run = /\/runs\/(\d+)\/jobs/.exec(endpoint);
				if (run) return { total_count: jobs[run[1]].length, jobs: jobs[run[1]] };
				return {
					workflow_runs: heads.map((sha, index) => ({
						id: 2 - index,
						head_sha: sha,
						conclusion: 'success',
						event: 'push'
					}))
				};
			},
			repo: {
				changedSince: () => changed,
				// The real reads: a folder above the app, which every driver names, is none of it.
				repositoryPorts: (files) => portsOf(files),
				unitScope: () => assert.fail('no desktop lane is scoped'),
				commonChecks: () => new Set()
			}
		}
	);
	return values;
}

module.exports = { pushAfter };
