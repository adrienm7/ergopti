// tools/ci/verdicts/macos-apple-verdict.cjs
'use strict';

/**
 * ============================================================================
 * MODULE: Verdict Of The Apple Silicon Cells
 * DESCRIPTION:
 * The cells only an Apple silicon Mac can run stand beside the stages of the macOS
 * lane (applePlan of macos-stage-roles.cjs), so that a Mac GitHub does not have hides
 * no other result. This verdict says what each of them proved:
 *   proven      it ran and succeeded; the evidence of a launch is checked as the
 *               stage verdict checks its own
 *   failed      it ran and failed
 *   not proven  GitHub never started it, or what it receives never came
 * A failure turns the run red. So does a macOS 15 cell not proven in a run that
 * publishes, and on main. macOS 26 on Apple silicon holds nothing back: GitHub serves
 * it too rarely (maintainer, 2026-12-24). The lots not proven leave as an output,
 * which « Verdict (Not proven on Apple silicon) » shows as a red job of a run it does
 * not fail, and the report gives the last date each was proven: a cell nobody ran is
 * never shown as passed.
 * ============================================================================
 */

const assert = require('node:assert/strict');
const fs = require('node:fs');
const {
	applePlan,
	environmentContext,
	humanLot,
	identity,
	readReceipts,
	record
} = require('./macos-stage-roles.cjs');
const { api, listAll } = require('../release/managed-ollama-handoff.cjs');
const {
	readColdBootstrapEvidence,
	readEvidence,
	readGuardianEvidence,
	verifyMacCells
} = require('../../test/desktop-ci-evidence.cjs');
const { partitionRecords } = require('../../test/lib/macos-launch-records.cjs');
const {
	environmentContext: qualificationContext
} = require('../release/dev-release-qualification.cjs');

const STAGES = Object.freeze(['e2e', 'testbuild']);
const NOT_PROVEN = 'not proven on Apple silicon';
// The host whose Macs GitHub serves too rarely to wait for: macOS 26 on Apple silicon.
const OPTIONAL_HOST = 'host';
// How many earlier runs are read for the last proof of a cell, the newest first.
const EARLIER_RUNS = 30;

/** The receipt a cell left, once it is the one this run could have recorded. */
function receiptOf(stage, cell, receipts, context) {
	const found = receipts.filter(
		(receipt) => receipt.stage === stage && identity(receipt.cell) === identity(cell)
	);
	assert.ok(found.length <= 1, 'Duplicate Apple silicon receipt');
	const [receipt] = found;
	if (!receipt) return null;
	const prior = { context: receipt.context, chain: receipt.prior };
	assert.deepEqual(
		receipt,
		record(stage, cell, receipt.result, prior, context, receipt.host, receipt.attempt),
		'Altered Apple silicon receipt'
	);
	return receipt;
}

/** What a cell without a receipt did: GitHub lists no step for one it never started. */
function withoutReceipt(lot, jobs) {
	const job = jobs.find(({ name }) => name.endsWith(` (${lot})`));
	if (!job) return { state: 'unproven', reason: 'an earlier job did not deliver' };
	return job.steps.length > 0
		? { state: 'failed', reason: 'it ran and left no receipt' }
		: { state: 'unproven', reason: 'GitHub never started it' };
}

/**
 * Judges every Apple silicon cell of a run.
 * @param {object[]} receipts Every stage receipt of the run.
 * @param {object[]} jobs The jobs of its latest attempt (Actions API).
 * @param {object} context The run, as the stage receipts name it.
 * @returns {{lot: string, stage: string, cell: object, state: string, reason: string}[]}
 */
function judge(receipts, jobs, context) {
	const rows = STAGES.flatMap((stage) =>
		applePlan(stage, context).map((cell) => {
			const lot = humanLot(stage, cell);
			const receipt = receiptOf(stage, cell, receipts, context);
			const found = receipt
				? { state: receipt.result === 'success' ? 'proven' : 'failed', reason: receipt.result }
				: withoutReceipt(lot, jobs);
			return { lot, stage, cell, ...found };
		})
	);
	// The cell that receives the native build refuses a missing one: its red says
	// nothing of the code.
	const build = rows.find(({ cell }) => cell.role === 'managed-ollama-build');
	const receiver = rows.find(({ cell }) => cell.role === 'managed-ollama-native');
	if (build?.state === 'unproven' && receiver.state === 'failed')
		Object.assign(receiver, { state: 'unproven', reason: 'the build it receives never ran' });
	return rows;
}

/** Whether a missing Mac may leave this cell unproven in a run that publishes. */
const isOptional = ({ cell }) => cell.architecture === OPTIONAL_HOST;

/**
 * Whether the rows turn the run red.
 * @param {object[]} rows What judge returned.
 * @param {boolean} isStrict Whether the run publishes, or could (main).
 */
const isRed = (rows, isStrict) =>
	rows.some((row) => row.state === 'failed') ||
	(isStrict && rows.some((row) => row.state === 'unproven' && !isOptional(row)));

/**
 * When each lot last ran and passed.
 * @param {string[]} lots The lots to look for.
 * @param {object[]} runs Earlier runs of the workflow, the newest first.
 * @param {(run: object) => Promise<object[]>} jobsOf Reads the jobs of a run.
 * @returns {Promise<Map<string, string>>} The day (UTC) by lot, for those found.
 */
async function lastProven(lots, runs, jobsOf) {
	const found = new Map();
	for (const run of runs) {
		if (found.size === lots.length) break;
		const jobs = await jobsOf(run);
		for (const lot of lots.filter((name) => !found.has(name)))
			if (jobs.some((job) => job.conclusion === 'success' && job.name.endsWith(` (${lot})`)))
				found.set(lot, run.created_at.slice(0, 'YYYY-MM-DD'.length));
	}
	return found;
}

/** Adds to the reason of each unproven row when its cell last passed. */
async function withLastProof(rows, repository, runId) {
	const missing = rows.filter(({ state }) => state === 'unproven');
	if (missing.length === 0) return rows;
	const { workflow_runs: runs } = await api(
		`${repository}/actions/workflows/ci.yml/runs?status=completed&per_page=${EARLIER_RUNS}`
	);
	const proofs = await lastProven(
		missing.map(({ lot }) => lot),
		runs.filter(({ id }) => String(id) !== runId),
		(run) => listAll(`${repository}/actions/runs/${run.id}/jobs?filter=latest`, 'jobs')
	);
	return rows.map((row) => {
		if (row.state !== 'unproven') return row;
		const day = proofs.get(row.lot);
		const last = day ? `last proven on ${day}` : `not proven in the ${EARLIER_RUNS} runs before`;
		return { ...row, reason: `${row.reason}; ${last}` };
	});
}

/** The report of a run, for its summary. */
function report(rows) {
	const titles = { failed: 'Failed', unproven: 'Not proven on Apple silicon', proven: 'Proven' };
	const list = Object.entries(titles).flatMap(([state, title]) => {
		const found = rows.filter((row) => row.state === state);
		if (found.length === 0) return [];
		const lines = found.map(
			({ lot, reason }) => `- ${lot}${state === 'proven' ? '' : `: ${reason}`}`
		);
		return [`### ${title}`, '', ...lines, ''];
	});
	return ['## Apple silicon', '', ...list].join('\n');
}

async function main([receiptsAt, evidenceAt, ...rest]) {
	assert.ok(evidenceAt && rest.length === 0, 'Usage: <receipts> <evidence>');
	const context = environmentContext();
	const repository = `/repos/${process.env.GITHUB_REPOSITORY}`;
	const jobs = await listAll(
		`${repository}/actions/runs/${context.run_id}/jobs?filter=latest`,
		'jobs'
	);
	const receipts = fs.existsSync(receiptsAt) ? readReceipts(receiptsAt) : [];
	const rows = await withLastProof(judge(receipts, jobs, context), repository, context.run_id);
	const launched = rows
		.filter(({ stage, state }) => stage === 'testbuild' && state === 'proven')
		.map(({ cell }) => cell);
	if (launched.length > 0) {
		const { own } = partitionRecords(launched, {
			evidence: readEvidence(evidenceAt),
			coldBootstrap: readColdBootstrapEvidence(evidenceAt),
			guardian: readGuardianEvidence(evidenceAt)
		});
		verifyMacCells(launched, own, context.source_sha, qualificationContext());
	}
	const text = report(rows);
	console.log(text);
	fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, text);
	for (const { lot, state, reason } of rows)
		if (state === 'failed') console.log(`::error::${lot} failed on Apple silicon: ${reason}`);
		else if (state === 'unproven') console.log(`::warning::${lot} is ${NOT_PROVEN}: ${reason}`);
	const unproven = rows.filter(({ state }) => state === 'unproven').map(({ lot }) => lot);
	// The probes of macOS 26 leave the qualification receipts a release publishes.
	const probes = rows.find(({ cell }) => cell.role === 'launcher-native');
	fs.appendFileSync(
		process.env.GITHUB_OUTPUT,
		`unproven=${unproven.join('; ')}\nreceipts=${probes.state === 'proven'}\n`
	);
	if (isRed(rows, context.release || process.env.GITHUB_REF_NAME === 'main')) process.exitCode = 1;
}

module.exports = { isRed, judge, lastProven, report };
if (require.main === module)
	main(process.argv.slice(2)).catch((error) => {
		console.error('[FAIL] Apple silicon verdict: ' + error.message);
		process.exitCode = 1;
	});
