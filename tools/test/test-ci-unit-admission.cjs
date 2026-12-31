// tools/test/test-ci-unit-admission.cjs

/**
 * ==============================================================================
 * MODULE: Common Unit Admission Tests
 * DESCRIPTION:
 * The Common verdict reads each lot's job from the GitHub API before it trusts
 * any journal. These hold every job it refuses, the lagging records it reads
 * again.
 *
 * ROOT CAUSE ENCODED:
 * Only slow workflow tests reached this admission, so a lot that never ran, or
 * one whose writer step failed, could be counted with every quick check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Results = require('../ci/verdicts/validate-js-feature-results.cjs');
const {
	HEAD,
	UNIT,
	WRITER,
	OTHER_WRITER,
	journalRows,
	step,
	job,
	plantedRun
} = require('./fixtures/common-unit-run.cjs');

const IDENTITY = { head_sha: HEAD, run_id: '5', run_attempt: '2' };
const PLAN = {
	metadata: {
		Menus: { suite: 'js', feature: 'menus' },
		Wiring: { suite: 'js', feature: 'integration-wiring' }
	}
};
const INTEGRATION = 'Common / Integration tests (Wiring)';
const jobs = (unit = {}, ...others) => [job(UNIT, unit), job(INTEGRATION), ...others];
const select = (list, identity = IDENTITY) => Results.selectUnitJobs(PLAN, list, identity);
const refused = (list, message, identity) =>
	assert.throws(() => select(list, identity), { message: message }, JSON.stringify(list));
const says = (text) => `Common Unit admission refused: ${text}`;

function eachLotIsItsSuccessfulJob() {
	assert.deepEqual(select(jobs()), {
		menus: { suite: 'js', job_id: '1', run_attempt: '2' },
		'integration-wiring': { suite: 'js', job_id: '2', run_attempt: '2' }
	});
	// An earlier attempt is replaced, and a skipped bare stage row ran nothing.
	const earlier = job(UNIT, { id: 7, run_attempt: 1, conclusion: 'failure' });
	const skipped = { id: 8, name: 'Common / Unit tests', conclusion: 'skipped', steps: [] };
	const foreign = { id: 9, name: 'Linux / Build', steps: [step('Set up job')] };
	const nameless = { id: 10 };
	assert.equal(select(jobs({}, earlier, skipped, foreign, nameless)).menus.job_id, '1');
	// A rerun that did not execute a lot again lists a copy of the first one.
	const at = { started_at: '2026-01-01T00:00:00Z', completed_at: '2026-01-01T00:01:00Z' };
	const first = job(UNIT, { id: 7, run_attempt: 1, ...at });
	assert.equal(select(jobs(at, first)).menus.run_attempt, '1');
	// The step records prove a job whose own record is never refreshed.
	const stale = {
		status: 'in_progress',
		conclusion: null,
		steps: [
			step('Set up job', { number: 1 }),
			step(WRITER),
			step('Optional', { number: 3, conclusion: 'skipped' }),
			step('Complete job', { number: 10 })
		]
	};
	assert.equal(select(jobs(stale)).menus.job_id, '1');
	stale.steps.reverse();
	assert.equal(select(jobs(stale)).menus.job_id, '1');
}

function anUnfinishedJobIsRefused() {
	const done = step('Complete job', { number: 10 });
	const stale = { status: 'in_progress', conclusion: null, steps: [step(WRITER), done] };
	const notSuccessful = /Common Unit admission refused: latest Unit lot did not succeed: /;
	for (const more of [
		{ status: 'queued' },
		{ conclusion: 'failure' },
		{ steps: undefined },
		{ steps: [] },
		{ steps: [done, step(WRITER, { number: 11 })] },
		{ steps: [step(WRITER), { ...done, status: 'in_progress' }] },
		{ steps: [step(WRITER), { ...done, conclusion: 'failure' }] },
		{ steps: [step(WRITER, { status: 'in_progress' }), done] },
		{ steps: [step(WRITER, { conclusion: 'failure' }), done] }
	])
		assert.throws(() => select(jobs({ ...stale, ...more })), notSuccessful, JSON.stringify(more));
	const long = 'x'.repeat(100);
	assert.throws(
		() => select(jobs({ status: 5, conclusion: 7 })),
		/"status":null,"conclusion":null}$/
	);
	refused(
		jobs({ status: long, conclusion: long }),
		says(
			'latest Unit lot did not succeed: ' +
				JSON.stringify({
					lot: UNIT,
					feature: 'menus',
					suite: 'js',
					job_id: '1',
					run_attempt: '2',
					status: long.slice(0, 64),
					conclusion: long.slice(0, 64)
				})
		)
	);
}

function aForeignOrMissingJobIsRefused() {
	for (const identity of [
		null,
		{ ...IDENTITY, head_sha: 'dev' },
		{ ...IDENTITY, head_sha: HEAD + 'a' },
		{ ...IDENTITY, run_id: '0' },
		{ ...IDENTITY, run_attempt: '1.5' }
	])
		refused(jobs(), says('invalid API identity'), identity);
	const filler = (count) =>
		Array.from({ length: count }, (_, i) => ({ id: 100 + i, name: 'Linux / Build' }));
	refused('jobs', says('invalid job census'));
	refused(filler(1001), says('invalid job census'));
	refused(filler(1000), says(`missing Unit lot ${UNIT}`));
	refused([job(UNIT)], says(`missing Unit lot ${INTEGRATION}`));
	for (const id of [0, 1.5, 'x', 2]) refused(jobs({ id }), says('duplicate or invalid job ID'));
	const named = says('foreign Unit name or writer');
	refused(jobs({}, { id: 9, name: 'Common / Unit tests (Other)' }), named);
	refused(jobs({}, { id: 9, name: 'Elsewhere', steps: [step(WRITER)] }), named);
	refused(jobs({}, { id: 9, name: 'Common / Unit tests', conclusion: 'success' }), named);
	refused(
		jobs({}, { id: 9, name: 'Common / Unit tests', conclusion: 'skipped', steps: [step(WRITER)] }),
		named
	);
	for (const more of [
		{ run_id: 6 },
		{ head_sha: 'b'.repeat(40) },
		{ run_attempt: 3 },
		{ run_attempt: 0 }
	])
		refused(jobs(more), says('foreign or future Unit execution'));
	refused(jobs({}, job(UNIT, { id: 9 })), says('ambiguous latest Unit execution'));
	// GitHub can list a job twice when it started it once; only that record is left out.
	const at = { created_at: '2026-01-01T00:00:00Z' };
	const phantom = {
		...at,
		id: 9,
		status: 'queued',
		conclusion: null,
		completed_at: null,
		runner_id: null,
		steps: []
	};
	assert.equal(select(jobs(at, job(UNIT, phantom))).menus.job_id, '1');
	refused(
		jobs(at, job(UNIT, { ...phantom, runner_id: 4 })),
		says('ambiguous latest Unit execution')
	);
}

function theWriterStepDecides() {
	refused(
		jobs({ steps: [step(WRITER), step(OTHER_WRITER)] }),
		says('Unit writer of another stage: {"lot":"' + UNIT + '","feature":"menus"}')
	);
	const missing = /^Common Unit admission refused: missing or failed Unit writer: /;
	const failure = (steps) => {
		try {
			select(jobs({ steps }));
		} catch (error) {
			assert.match(error.message, missing, JSON.stringify(steps));
			return error;
		}
		assert.fail('accepted ' + JSON.stringify(steps));
	};
	for (const steps of [
		undefined,
		[],
		[step(WRITER, { conclusion: 'failure' })],
		[step(WRITER), step(WRITER)],
		[step(WRITER, { status: 'waiting' })]
	])
		assert.equal(failure(steps).writerStepLag, undefined, JSON.stringify(steps));
	for (const status of ['pending', 'queued', 'in_progress'])
		assert.equal(failure([step(WRITER, { status })]).writerStepLag, true, status);
	const long = 'y'.repeat(100);
	const many = Array(4).fill(step(WRITER, { status: long, conclusion: long, number: 'n' }));
	const detail = JSON.parse(failure(many).message.replace(missing, ''));
	const shown = { number: null, status: long.slice(0, 64), conclusion: long.slice(0, 64) };
	assert.deepEqual(detail, {
		lot: UNIT,
		feature: 'menus',
		suite: 'js',
		job_id: '1',
		run_attempt: '2',
		writer_count: 4,
		writers_truncated: true,
		writers: [shown, shown, shown]
	});
	const three = failure(many.slice(1)).message.replace(missing, '');
	assert.equal(JSON.parse(three).writers_truncated, false);
	const odd = failure([step(WRITER, { status: 5, conclusion: null })]);
	assert.deepEqual(JSON.parse(odd.message.replace(missing, '')).writers, [
		{ number: 2, status: null, conclusion: null }
	]);
	assert.equal(JSON.parse(odd.message.replace(missing, '')).writers_truncated, false);
}

/** The planted run with the reader of the one journal its passing check wrote. */
function received() {
	const planted = plantedRun();
	const { inventory, receipt, env } = planted;
	return { ...planted, journals: () => [journalRows(inventory, receipt, env)] };
}

async function theCurrentRunIsReceived() {
	const { inventory, env, lots, run, api, journals } = received();
	const whole = await Results.receiveUnit(
		inventory,
		env,
		api(() => lots),
		journals
	);
	assert.equal(whole.result.checks, 1);
	assert.equal(Object.keys(whole.selected).length, lots.length);
	await assert.rejects(
		Results.receiveUnit(
			inventory,
			{ ...env, COMMON_PREDECESSOR_RESULT: 'failure' },
			api(() => lots)
		),
		/^Error: Common Unit matrix did not succeed$/
	);
	await assert.rejects(
		Results.receiveUnit(
			inventory,
			{ ...env, COMMON_SCOPE: undefined },
			api(() => lots)
		),
		SyntaxError
	);
	// A writer record that lags is read again, at most eighteen times.
	const lagging = lots.map((each) =>
		each.id === 1 ? { ...each, steps: [step(WRITER, { status: 'queued' })] } : each
	);
	let reads = 0;
	const pauses = [];
	const pause = async (ms) => pauses.push(ms);
	const caught = api(() => (++reads < 3 ? lagging : lots));
	await Results.receiveUnit(inventory, env, caught, journals, pause);
	assert.deepEqual(pauses, [10000, 10000]);
	pauses.length = 0;
	await assert.rejects(
		Results.receiveUnit(
			inventory,
			env,
			api(() => lagging),
			journals,
			pause
		),
		/missing or failed Unit writer/
	);
	assert.equal(pauses.length, 17);
	pauses.length = 0;
	await assert.rejects(
		Results.receiveUnit(
			inventory,
			env,
			api(() => lots.slice(1)),
			journals,
			pause
		),
		/missing Unit lot/
	);
	assert.deepEqual(pauses, []);
	let answers = 0;
	const moved = api(
		() => lots,
		() => (++answers === 1 ? run : { ...run, head_branch: 'main' })
	);
	await assert.rejects(
		Results.receiveUnit(inventory, env, moved, journals),
		/^Error: Common Unit run identity changed while receiving evidence$/
	);
}

function journalsAreReadFromRegularFiles() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'journals-'));
	try {
		const lot = path.join(work, 'lot');
		fs.mkdirSync(lot);
		fs.writeFileSync(path.join(lot, 'timings.ndjson'), '{"a":1}\n');
		fs.writeFileSync(path.join(lot, 'notes.txt'), 'not a journal');
		fs.mkdirSync(path.join(work, 'timings.ndjson'));
		assert.deepEqual(Results.collectJournals(work), [[{ a: 1 }]]);
		fs.symlinkSync(lot, path.join(work, 'linked'));
		assert.throws(() => Results.collectJournals(work), /Refusing linked feature evidence: /);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

async function theDefaultPauseIsReal() {
	const { inventory, env, lots, api, journals } = received();
	const lagging = lots.map((each) =>
		each.id === 1 ? { ...each, steps: [step(WRITER, { status: 'queued' })] } : each
	);
	let reads = 0;
	const real = global.setTimeout;
	const pauses = [];
	global.setTimeout = (resolve, ms) => {
		pauses.push(ms);
		resolve();
	};
	try {
		await Results.receiveUnit(
			inventory,
			env,
			api(() => (++reads < 2 ? lagging : lots)),
			journals
		);
	} finally {
		global.setTimeout = real;
	}
	assert.deepEqual(pauses, [10000]);
}

process.exitCode = 1;
(async () => {
	journalsAreReadFromRegularFiles();
	eachLotIsItsSuccessfulJob();
	anUnfinishedJobIsRefused();
	aForeignOrMissingJobIsRefused();
	theWriterStepDecides();
	await theCurrentRunIsReceived();
	await theDefaultPauseIsReal();
	console.log('PASS Common Unit admission: each lot is its one successful job and writer');
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
});
