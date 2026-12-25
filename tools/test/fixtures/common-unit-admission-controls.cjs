// tools/test/fixtures/common-unit-admission-controls.cjs

/** Recording-only controls for the canonical source plan and actual Unit writer census. */
'use strict';

const assert = require('node:assert/strict');
const { createPlan, admitPlan, selectPlannedLot } = require('../../ci/scope/js-feature-matrix.cjs');
const {
	selectUnitJobs,
	receiveUnit
} = require('../../ci/verdicts/validate-js-feature-results.cjs');
const { prependObjectMember } = require('../lib/json-text-mutations.cjs');

/** Exercise the real admission functions without a Git, network or child-process actor. */
async function run() {
	let controls = 0;
	const inventory = {
		digest: 'b'.repeat(64),
		features: ['menus', 'input', 'integration-wiring'],
		checks: []
	};
	const context = { source: 'a'.repeat(40), ref: 'refs/heads/feature/example' };
	const plan = createPlan(inventory, context),
		encoded = JSON.stringify(plan);
	assert.deepEqual(admitPlan(inventory, context, encoded), plan);
	controls++;
	for (const lot of plan.matrix.lot)
		assert.deepEqual(selectPlannedLot(inventory, context, lot, encoded), plan.metadata[lot]);
	for (const lot of plan.integration_matrix.lot)
		assert.deepEqual(
			selectPlannedLot(inventory, context, lot, encoded, 'integration'),
			plan.metadata[lot]
		);
	controls++;
	for (const mutate of [
		(p) => {
			p.source_sha = 'c'.repeat(40);
		},
		(p) => {
			p.ref = 'refs/heads/main';
		},
		(p) => {
			p.inventory_sha256 = 'd'.repeat(64);
		},
		(p) => {
			p.matrix.lot.pop();
		},
		(p) => {
			p.integration_matrix.lot.pop();
		},
		(p) => {
			p.matrix.lot.push(p.integration_matrix.lot.pop());
		},
		(p) => {
			p.metadata.Menus.feature = 'input';
		},
		(p) => {
			delete p.metadata.Menus;
		},
		(p) => {
			p.metadata.Foreign = p.metadata.Menus;
		},
		(p) => {
			p.extra = true;
		}
	]) {
		const changed = structuredClone(plan);
		mutate(changed);
		assert.throws(
			() => admitPlan(inventory, context, JSON.stringify(changed)),
			/complete authored inventory/
		);
		controls++;
	}
	for (const missing of [undefined, '', '{}', prependObjectMember(encoded, '"schema_version":0')]) {
		assert.throws(() => admitPlan(inventory, context, missing), /complete authored inventory/);
		controls++;
	}
	assert.throws(
		() => selectPlannedLot(inventory, context, 'foreign', encoded),
		/Unknown Common lot/
	);
	controls++;
	const identity = { head_sha: context.source, run_id: '123', run_attempt: '2' };
	const stageJob = (stage, writer) => (lot, index) => ({
		id: index + 1,
		run_id: 123,
		run_attempt: 2,
		head_sha: context.source,
		name: 'Common / ' + stage + ' (' + lot + ')',
		status: 'completed',
		conclusion: 'success',
		steps: [{ name: writer, status: 'completed', conclusion: 'success' }]
	});
	const jobs = [
		...plan.matrix.lot.map(stageJob('Unit tests', 'Run shared validation suite')),
		...plan.integration_matrix.lot
			.map(stageJob('Integration tests', 'Run shared integration suite'))
			.map((job, index) => ({ ...job, id: 50 + index }))
	];
	assert.equal(Object.keys(selectUnitJobs(plan, jobs, identity)).length, 6);
	controls++;
	// An Integration lot runs only as an Integration job, with its own writer.
	{
		const integrationAt = jobs.findIndex((job) => job.name.includes('/ Integration tests ('));
		const asUnit = structuredClone(jobs);
		asUnit[integrationAt].name = asUnit[integrationAt].name.replace(
			'/ Integration tests (',
			'/ Unit tests ('
		);
		assert.throws(() => selectUnitJobs(plan, asUnit, identity), /Common Unit admission refused/);
		const unitWriter = structuredClone(jobs);
		unitWriter[integrationAt].steps[0].name = 'Run shared validation suite';
		assert.throws(() => selectUnitJobs(plan, unitWriter, identity), /another stage/);
		const missing = jobs.filter((job, index) => index !== integrationAt);
		assert.throws(() => selectUnitJobs(plan, missing, identity), /missing Unit lot/);
		controls++;
	}
	// A job record left "in_progress" after every step, "Complete job" included,
	// succeeded is admitted on its steps (run 39836200270); any gap still refuses.
	const staleRecord = (mutateSteps) => {
		const changed = structuredClone(jobs);
		changed[0].status = 'in_progress';
		changed[0].conclusion = null;
		changed[0].steps = [
			...changed[0].steps.map((step, index) => ({ ...step, number: index + 2 })),
			{
				name: 'Post Run actions/checkout@v4',
				status: 'completed',
				conclusion: 'skipped',
				number: 20
			},
			{ name: 'Complete job', status: 'completed', conclusion: 'success', number: 21 }
		];
		mutateSteps(changed[0].steps);
		return changed;
	};
	assert.equal(
		selectUnitJobs(
			plan,
			staleRecord(() => {}),
			identity
		).menus.job_id,
		'1'
	);
	controls++;
	for (const mutateSteps of [
		(steps) => steps.pop(),
		(steps) => {
			steps.at(-1).conclusion = 'failure';
		},
		(steps) => {
			steps.at(-1).status = 'in_progress';
		},
		(steps) => {
			steps[0].conclusion = 'cancelled';
		}
	]) {
		assert.throws(
			() => selectUnitJobs(plan, staleRecord(mutateSteps), identity),
			/Common Unit admission refused/
		);
		controls++;
	}
	const queuedRecord = staleRecord(() => {});
	queuedRecord[0].status = 'queued';
	assert.throws(
		() => selectUnitJobs(plan, queuedRecord, identity),
		/latest Unit lot did not succeed/
	);
	controls++;
	const retained = structuredClone(jobs);
	retained[0].run_attempt = 1;
	assert.equal(selectUnitJobs(plan, retained, identity).menus.run_attempt, '1');
	controls++;
	const older = { ...structuredClone(jobs[0]), id: 99, run_attempt: 1, conclusion: 'failure' };
	assert.equal(selectUnitJobs(plan, [...jobs, older], identity).menus.run_attempt, '2');
	controls++;
	// Run 48094052678: gh run rerun --failed listed the lots it did not run
	// again as copies under attempt 2, with attempt 1's times; their journals
	// name attempt 1, the attempt that really ran them.
	const times = { started_at: '2026-12-08T15:40:00Z', completed_at: '2026-12-08T15:52:00Z' };
	const ran = { ...structuredClone(jobs[0]), id: 98, run_attempt: 1, ...times };
	const copied = [{ ...structuredClone(jobs[0]), ...times }, ...jobs.slice(1), ran];
	assert.equal(selectUnitJobs(plan, copied, identity).menus.run_attempt, '1');
	const rerun = [
		{
			...structuredClone(jobs[0]),
			started_at: '2026-12-08T16:40:00Z',
			completed_at: times.completed_at
		},
		...jobs.slice(1),
		ran
	];
	assert.equal(selectUnitJobs(plan, rerun, identity).menus.run_attempt, '2');
	controls++;
	// Run 48110011159: attempt 1's Integration stage, skipped before its matrix
	// expanded, stayed listed under its bare name with no steps beside the lots
	// attempt 2 ran. It is not a foreign lot; a bare row that ran is.
	const unexpanded = {
		id: 97,
		run_id: 123,
		run_attempt: 1,
		head_sha: context.source,
		name: 'Common / Integration tests',
		status: 'completed',
		conclusion: 'skipped',
		steps: []
	};
	assert.equal(Object.keys(selectUnitJobs(plan, [...jobs, unexpanded], identity)).length, 6);
	for (const ran of [
		{ ...unexpanded, conclusion: 'success' },
		{ ...unexpanded, steps: [{ name: 'Run shared integration suite', status: 'completed' }] },
		{ ...unexpanded, name: 'Common / Unit tests (foreign)' }
	])
		assert.throws(() => selectUnitJobs(plan, [...jobs, ran], identity), /foreign Unit name/);
	assert.throws(
		() => selectUnitJobs(plan, [...jobs.slice(0, -1), unexpanded], identity),
		/missing Unit lot/
	);
	controls++;
	// Retain the refused API status with the exact role and highest attempt.
	for (const [status, conclusion] of [
		['queued', null],
		['in_progress', null],
		['completed', 'failure'],
		['unknown'.repeat(20), null]
	]) {
		const changed = structuredClone(jobs);
		changed[0].status = status;
		changed[0].conclusion = conclusion;
		assert.throws(
			() => selectUnitJobs(plan, changed, identity),
			(error) => {
				const prefix = 'Common Unit admission refused: latest Unit lot did not succeed: ';
				assert.ok(error.message.startsWith(prefix));
				assert.deepEqual(JSON.parse(error.message.slice(prefix.length)), {
					lot: changed[0].name,
					feature: 'menus',
					suite: 'js',
					job_id: '1',
					run_attempt: '2',
					status: status.slice(0, 64),
					conclusion
				});
				return true;
			}
		);
		controls++;
	}
	// The refusal must identify the exact API observation, without copying arbitrary step text.
	for (const mutate of [
		(job) => {
			delete job.steps;
		},
		(job) => {
			job.steps = [];
		},
		(job) => {
			job.steps[0].status = 'in_progress';
		},
		(job) => {
			job.steps[0].conclusion = 'failure';
		},
		(job) => {
			job.steps[0].conclusion = 'skipped';
		},
		(job) => {
			job.steps.push(structuredClone(job.steps[0]));
		},
		(job) => {
			job.steps = Array.from({ length: 4 }, () => structuredClone(job.steps[0]));
		},
		(job) => {
			delete job.steps[0].status;
		},
		(job) => {
			job.steps[0].conclusion = null;
		}
	]) {
		const changed = structuredClone(jobs);
		changed[0].steps[0].number = 17;
		changed[0].steps.push({
			name: 'Private unrelated step text',
			status: 'completed',
			conclusion: 'success'
		});
		mutate(changed[0]);
		assert.throws(
			() => selectUnitJobs(plan, changed, identity),
			(error) => {
				const prefix = 'Common Unit admission refused: missing or failed Unit writer: ';
				assert.ok(error.message.startsWith(prefix));
				const detail = JSON.parse(error.message.slice(prefix.length));
				const writers =
					changed[0].steps?.filter((step) => step.name === 'Run shared validation suite') || [];
				assert.equal(detail.lot, changed[0].name);
				assert.equal(detail.feature, 'menus');
				assert.equal(detail.suite, 'js');
				assert.equal(detail.job_id, '1');
				assert.equal(detail.run_attempt, '2');
				assert.equal(detail.writer_count, writers.length);
				assert.equal(detail.writers_truncated, writers.length > 3);
				assert.deepEqual(
					detail.writers,
					writers.slice(0, 3).map((step) => ({
						number: 17,
						status: typeof step.status === 'string' ? step.status : null,
						conclusion: typeof step.conclusion === 'string' ? step.conclusion : null
					}))
				);
				assert.ok(!error.message.includes('Private unrelated step text'));
				return true;
			}
		);
		controls++;
	}
	for (const mutate of [
		(j) => {
			j.pop();
		},
		(j) => {
			j[0].name = 'YAML, shared code & web / Unit tests (Menus)';
		},
		(j) => {
			j[0].name = 'Common / Unit tests (foreign)';
		},
		(j) => {
			j[0].head_sha = 'c'.repeat(40);
		},
		(j) => {
			j[0].run_id = 124;
		},
		(j) => {
			j[0].run_attempt = 3;
		},
		(j) => {
			j[0].run_attempt = 0;
		},
		(j) => {
			j[0].conclusion = 'failure';
		},
		(j) => {
			j[0].status = 'in_progress';
		},
		(j) => {
			j[0].steps = [];
		},
		(j) => {
			j[0].steps[0].conclusion = 'skipped';
		},
		(j) => {
			j[0].steps.push(structuredClone(j[0].steps[0]));
		},
		(j) => {
			j.push({ ...structuredClone(j[0]), id: 90 });
		},
		(j) => {
			j.push(structuredClone(j[0]));
		},
		(j) => {
			j.push({ ...structuredClone(j[0]), id: 90, run_attempt: 1 });
			j[0].conclusion = 'failure';
		},
		(j) => {
			j.push({ ...structuredClone(j[0]), id: 90, name: 'Foreign writer' });
		}
	]) {
		const changed = structuredClone(jobs);
		mutate(changed);
		assert.throws(() => selectUnitJobs(plan, changed, identity), /Common Unit admission refused/);
		controls++;
	}
	for (const result of ['', undefined, 'failure', 'cancelled', 'skipped']) {
		let calls = 0;
		await assert.rejects(
			() =>
				receiveUnit(
					inventory,
					{ COMMON_PREDECESSOR_RESULT: result },
					() => {
						calls++;
					},
					() => {
						calls++;
					}
				),
			/matrix did not succeed/
		);
		assert.equal(calls, 0);
		controls++;
	}
	let calls = 0;
	await assert.rejects(
		() =>
			receiveUnit(
				inventory,
				{
					COMMON_PREDECESSOR_RESULT: 'success',
					GITHUB_SHA: context.source,
					GITHUB_REF: context.ref,
					COMMON_PLAN: '{}'
				},
				() => {
					calls++;
				},
				() => {
					calls++;
				}
			),
		/complete authored inventory/
	);
	assert.equal(calls, 0);
	controls++;
	const { fixture, reader } = require('./site-deploy-admission-controls.cjs');
	const actualEnv = {
		GITHUB_ACTIONS: 'true',
		GITHUB_REPOSITORY: 'adrienm7/ergopti',
		GITHUB_REPOSITORY_ID: '11',
		GITHUB_WORKFLOW: 'CI',
		GITHUB_EVENT_NAME: 'push',
		GITHUB_SHA: context.source,
		GITHUB_REF: context.ref,
		GITHUB_RUN_ID: '123',
		GITHUB_RUN_ATTEMPT: '2',
		COMMON_PREDECESSOR_RESULT: 'success',
		COMMON_PLAN: encoded,
		COMMON_SCOPE: '{"mode":"full","lots":{}}'
	};
	const model = () => {
		const value = fixture();
		value.jobs = structuredClone(jobs);
		value.run.status = 'in_progress';
		value.run.conclusion = null;
		return value;
	};
	const admitted = await receiveUnit(inventory, actualEnv, reader(model()).readApi, null);
	assert.equal(admitted.result, null);
	assert.equal(Object.keys(admitted.selected).length, 6);
	controls++;
	// A completed lot whose writer step record still reads "pending" is re-read,
	// not refused, and stays refused when the record never completes (run 39785389458).
	const laggingReader = (lagReads) => {
		const base = reader(model()).readApi;
		let jobReads = 0;
		return (endpoint) => {
			const value = base(endpoint);
			if (!/\/jobs\?/.test(endpoint) || ++jobReads > lagReads) return value;
			for (const job of value.jobs)
				for (const step of job.steps || [])
					if (step.name.startsWith('Run shared')) {
						step.status = 'pending';
						step.conclusion = null;
					}
			return value;
		};
	};
	const pauses = [];
	const recordPause = async (ms) => {
		pauses.push(ms);
	};
	const caughtUp = await receiveUnit(inventory, actualEnv, laggingReader(2), null, recordPause);
	assert.equal(Object.keys(caughtUp.selected).length, 6);
	assert.deepEqual(pauses, [10000, 10000], 'each lagging observation waits once before a re-read');
	controls++;
	pauses.length = 0;
	await assert.rejects(
		() => receiveUnit(inventory, actualEnv, laggingReader(Infinity), null, recordPause),
		/missing or failed Unit writer/
	);
	assert.equal(pauses.length, 17, 'a writer that never completes is refused after eighteen reads');
	controls++;
	const singleInventory = {
		...inventory,
		checks: inventory.features.map((feature, index) => ({
			id: feature,
			feature,
			ordinal: index + 1,
			name: feature,
			repro: 'node fixture.cjs'
		}))
	};
	const evidence = () =>
		singleInventory.checks.map((check) => [
			{
				type: 'suite',
				platform: 'linux',
				schema_version: 1,
				suite: 'js',
				mode: 'feature',
				jobs: 1,
				feature: check.feature,
				planned_count: 1,
				inventory_sha256: inventory.digest,
				ci_source_sha: context.source,
				ci_run_id: '123',
				ci_run_attempt: '2'
			},
			{
				type: 'start',
				ordinal: 1,
				check_id: check.id,
				global_ordinal: check.ordinal,
				name: check.name
			},
			{
				type: 'result',
				ordinal: 1,
				check_id: check.id,
				global_ordinal: check.ordinal,
				name: check.name,
				reproduce: check.repro,
				status: 'PASS',
				exit_code: 0,
				signal: null,
				error_code: null,
				duration_ms: 1
			},
			{
				type: 'complete',
				executed_count: 1,
				passed: 1,
				failed: 0,
				child_duration_ms: 1,
				duration_ms: 2
			}
		]);
	assert.equal(
		(await receiveUnit(singleInventory, actualEnv, reader(model()).readApi, evidence)).result
			.checks,
		3
	);
	controls++;
	const stale = evidence();
	stale[0][0].ci_run_attempt = '1';
	await assert.rejects(
		() => receiveUnit(singleInventory, actualEnv, reader(model()).readApi, () => stale),
		/highest actual Unit writer attempt/
	);
	controls++;
	const failed = model();
	failed.jobs[0].conclusion = 'failure';
	calls = 0;
	await assert.rejects(
		() =>
			receiveUnit(singleInventory, actualEnv, reader(failed).readApi, () => {
				calls++;
				return evidence();
			}),
		/did not succeed/
	);
	assert.equal(calls, 0);
	controls++;
	const changed = model();
	changed.finalRun = { ...changed.run, head_branch: 'changed' };
	await assert.rejects(
		() => receiveUnit(singleInventory, actualEnv, reader(changed).readApi, evidence),
		/identity changed/
	);
	controls++;
	return controls;
}

module.exports = { run };
