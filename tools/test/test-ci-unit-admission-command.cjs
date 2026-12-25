// tools/test/test-ci-unit-admission-command.cjs

/**
 * ==============================================================================
 * MODULE: Common Unit Admission Command Tests
 * DESCRIPTION:
 * Runs the command of the Common verdict job, and the one that only admits the
 * jobs, against a planted GitHub and planted journals.
 *
 * ROOT CAUSE ENCODED:
 * The command itself had no quick test, so what it prints and when it fails
 * were only seen in a workflow.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { WORKFLOW, plantedRun } = require('./fixtures/common-unit-run.cjs');

const script = require.resolve('../ci/validate-js-feature-results.cjs');

/** One feature's journal, as the run of its single selected check writes it. */
function journalOf(inventory, check, env) {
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
	return rows.map((row) => JSON.stringify(row) + '\n').join('');
}

/** The verdict's command on a planted run, its API served from a preload. */
function theCommandReceivesTheRun() {
	const { inventory, env, lots, run, receipt } = plantedRun();
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'verdict-'));
	try {
		const stub = path.join(work, 'stub.cjs');
		const served = JSON.stringify({ run, workflow: WORKFLOW, jobs: lots });
		const answer = `{ readGitHubApi: (endpoint) => {
			const served = ${served};
			if (endpoint.includes('/jobs?')) return { total_count: served.jobs.length, jobs: served.jobs };
			return endpoint.includes('/workflows/') ? served.workflow : served.run;
		} }`;
		const reader = require.resolve('../ci/github-api-read.cjs');
		fs.writeFileSync(stub, preloadPatch([[reader, answer]]));
		const command = (argument) =>
			spawnSync(process.execPath, ['--require', stub, script, argument], {
				encoding: 'utf8',
				env: { ...process.env, ...env }
			});
		const admitted = command('--admit-jobs');
		assert.equal(admitted.status, 0, admitted.stderr);
		const end = '\nCommon Unit jobs received; deferred JavaScript remains unqualified.\n';
		assert.ok(admitted.stdout.endsWith(end), admitted.stdout);
		assert.equal(JSON.parse(admitted.stdout.slice(0, -end.length)).result, null);
		const evidence = path.join(work, 'evidence');
		fs.mkdirSync(evidence);
		fs.writeFileSync(path.join(evidence, 'timings.ndjson'), journalOf(inventory, receipt, env));
		const whole = command(evidence);
		assert.equal(whole.status, 0, whole.stderr);
		assert.ok(
			whole.stdout.endsWith('\nCommon feature union: 1 checks passed exactly once.\n'),
			whole.stdout
		);
		assert.ok(whole.stdout.startsWith('{\n  "selected": {'), whole.stdout);
		// A journal of another attempt than the job that wrote it proves nothing.
		const older = { ...env, GITHUB_RUN_ATTEMPT: '1' };
		fs.writeFileSync(path.join(evidence, 'timings.ndjson'), journalOf(inventory, receipt, older));
		assert.equal(command(evidence).status, 1);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

/** The command of the verdict job, and the one that only admits the jobs. */
function theCommandRefusesAndSaysWhy() {
	const run = (args, more = {}) =>
		spawnSync(process.execPath, [script, ...args], {
			encoding: 'utf8',
			env: { ...process.env, ...more }
		});
	for (const args of [[], ['a', 'b']]) {
		const usage = run(args);
		assert.equal(usage.status, 1);
		assert.match(usage.stderr, /^Usage: node .*<downloaded-artifacts-directory>\|--admit-jobs\n$/);
	}
	const { env } = plantedRun();
	const failed = run(['--admit-jobs'], { ...env, COMMON_PREDECESSOR_RESULT: 'failure' });
	assert.equal(failed.status, 1);
	assert.equal(failed.stderr, 'Common Unit matrix did not succeed\n');
	assert.equal(failed.stdout, '');
	const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(script)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', '']);
}

theCommandReceivesTheRun();
theCommandRefusesAndSaysWhy();
console.log('PASS Common Unit admission command: it prints what it received and says why it fails');
