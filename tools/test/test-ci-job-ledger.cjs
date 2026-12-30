// tools/test/test-ci-job-ledger.cjs

/**
 * ==============================================================================
 * MODULE: CI Job Ledger Tests
 * DESCRIPTION:
 * A narrowed dev run skips what an earlier run already proved. These hold which
 * past run proves or condemns each part, on planted GitHub answers: a part is
 * never left out on a run that did not prove it.
 *
 * ROOT CAUSE ENCODED:
 * Only a slow planner test reached the ledger, so a run that proved nothing
 * could count as a proof, or a red job be forgotten, with every quick check
 * green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Ledger = require('../ci/verdicts/job-ledger.cjs');
const { API_PAGE_SIZE } = require('../ci/runner/github-api-page.cjs');

const REPOSITORY = 'planted-owner/planted.repo';
const PREFIX = `/repos/${REPOSITORY}/actions`;
const LISTING = `${PREFIX}/workflows/ci.yml/runs?branch=dev&status=completed&per_page=30`;
const sha = (n) => String(n).padStart(40, '0');
const PARTS = {
	app: { proof: 'App ok', red: (name) => name.startsWith('App') },
	web: { proof: 'Web ok', red: (name) => name.startsWith('Web') }
};
const job = (name, conclusion = 'success') => ({ name, conclusion });
const run = (id, more = {}) => ({
	id,
	head_sha: sha(id),
	conclusion: 'failure',
	event: 'push',
	...more
});

/** Reads the ledger of planted runs, each with its jobs, and keeps every read. */
function ledger(runs, jobsOf, { descends = () => true, parts = PARTS, batches } = {}) {
	const reads = [];
	const readApi = (endpoint) => {
		reads.push(endpoint);
		if (endpoint === LISTING) return { workflow_runs: runs };
		const [, id, page] = endpoint.match(
			new RegExp(
				`^${PREFIX}/runs/(\\d+)/jobs\\?filter=latest&per_page=${API_PAGE_SIZE}&page=(\\d+)$`
			)
		);
		const all = jobsOf[id] || [];
		const from = (page - 1) * API_PAGE_SIZE;
		return { total_count: all.length, jobs: all.slice(from, from + API_PAGE_SIZE) };
	};
	const io = { readApi, descends };
	if (batches) io.readApis = (endpoints) => (batches.push(endpoints), endpoints.map(readApi));
	return { ledger: Ledger.readLedger(REPOSITORY, parts, io), reads };
}

const none = { base: null, run: '', red: null };
const proof = (id, red = null) => ({ base: sha(id), run: String(id), red });

function theNewestProofAndTheRedBeforeIt() {
	const jobs = {
		3: [job('App unit', 'failure'), job('App ok', 'skipped'), job('Web ok')],
		2: [job('App unit', 'timed_out'), job('Web unit', 'failure')],
		1: [job('App ok'), job('Web ok')]
	};
	const red = { run: '3', sha: sha(3), job: 'App unit', jobs: ['App unit'], conclusion: 'failure' };
	assert.deepEqual(ledger([run(3), run(2), run(1)], jobs).ledger, {
		app: proof(1, red),
		web: proof(3)
	});
	// A red in the run that proves another job of the part stays.
	assert.deepEqual(ledger([run(5)], { 5: [job('App ok'), job('App e2e', 'cancelled')] }).ledger, {
		app: proof(5, {
			run: '5',
			sha: sha(5),
			job: 'App e2e',
			jobs: ['App e2e'],
			conclusion: 'cancelled'
		}),
		web: none
	});
}

/** A branch looks for its own red among those of dev, so each one is named. */
function everyRedJobOfAPartIsNamed() {
	const jobs = { 2: [job('App a', 'failure'), job('App b'), job('App c', 'timed_out')] };
	const { red } = ledger([run(2)], jobs).ledger.app;
	assert.deepEqual(red.jobs, ['App a', 'App c']);
	assert.deepEqual([red.job, red.conclusion], ['App a', 'failure']);
}

function eachRedConclusionCountsAndNoOther() {
	const only = { app: PARTS.app };
	for (const conclusion of ['failure', 'cancelled', 'timed_out', 'startup_failure'])
		assert.equal(
			ledger([run(1)], { 1: [job('App a', conclusion)] }, { parts: only }).ledger.app.red
				.conclusion,
			conclusion
		);
	for (const conclusion of ['success', 'skipped', 'neutral', null]) {
		const jobs = { 1: [job('App a', conclusion), job('Other', 'failure')] };
		assert.deepEqual(ledger([run(1)], jobs, { parts: only }).ledger.app, none, String(conclusion));
	}
}

function onlyProvingRunsCount() {
	const jobs = Object.fromEntries([1, 2, 3, 4, 5].map((id) => [id, [job('App ok')]]));
	const runs = [
		run(1, { conclusion: 'cancelled' }),
		run(2, { event: 'pull_request' }),
		run(3),
		run(4, { event: 'workflow_dispatch' })
	];
	const only = { app: PARTS.app };
	const seen = ledger(runs, jobs, { parts: only, descends: (head) => head !== sha(3) });
	assert.deepEqual(seen.ledger.app, proof(4));
	assert.deepEqual(
		seen.reads.slice(1).map((read) => read.match(/runs\/(\d+)/)[1]),
		['4']
	);
	const eventless = run(5);
	delete eventless.event;
	assert.deepEqual(ledger([eventless], jobs, { parts: only }).ledger.app, proof(5));
}

function runsAreReadTenAtATimeAndOnlyWhileAPartIsOpen() {
	const runs = Array.from({ length: 25 }, (_, i) => run(100 - i));
	const jobs = { 89: [job('App ok'), job('Web ok')] };
	const batches = [];
	const seen = ledger(runs, jobs, { batches });
	assert.deepEqual(seen.ledger, { app: proof(89), web: proof(89) });
	// Two batches of ten, each followed by the batch of its further pages.
	assert.deepEqual(
		batches.map((batch) => batch.length),
		[10, 0, 10, 0]
	);
	const asked = [];
	const empty = ledger([], {}, { batches: asked });
	assert.deepEqual(asked, [], 'without a past run no job list is asked for');
	assert.deepEqual(empty.ledger, { app: none, web: none });
	assert.deepEqual(empty.reads, [LISTING]);
}

function everyPageOfAJobListIsRead() {
	const filler = (count) => Array(count).fill(job('Other'));
	for (const count of [API_PAGE_SIZE, API_PAGE_SIZE + 1, 2 * API_PAGE_SIZE + 1]) {
		const jobs = { 1: [...filler(count - 1), job('App ok')] };
		const seen = ledger([run(1)], jobs, { parts: { app: PARTS.app } });
		assert.deepEqual(seen.ledger.app, proof(1), String(count));
		assert.equal(seen.reads.length - 1, Math.ceil(count / API_PAGE_SIZE), String(count));
	}
}

function aMalformedAnswerIsRefused() {
	const refused = (listing, jobs, message) => {
		const readApi = (endpoint) => (endpoint === LISTING ? listing : jobs);
		assert.throws(
			() => Ledger.readLedger(REPOSITORY, PARTS, { readApi, descends: () => true }),
			message,
			JSON.stringify([listing, jobs])
		);
	};
	const runs = { workflow_runs: [run(1)] };
	for (const listing of [null, {}, { workflow_runs: {} }])
		refused(listing, {}, /^Error: The CI run listing is malformed\.$/);
	for (const head of ['dev', '', `${sha(1)}0`, `0${sha(1)}`])
		refused(
			{ workflow_runs: [run(1), run(2, { head_sha: head })] },
			{},
			/^Error: A dev run has no valid head SHA\.$/
		);
	for (const answer of [null, {}, { jobs: [] }, { total_count: 0 }, { total_count: '0', jobs: [] }])
		refused(runs, answer, /^Error: The CI job listing is malformed\.$/);
	for (const repository of ['alone', 'a/b/c', 'a /b', '-a/b', 'a/-b', ''])
		assert.throws(
			() => Ledger.readLedger(repository, PARTS, {}),
			new RegExp(`^Error: Invalid repository: ${repository}$`),
			repository
		);
}

theNewestProofAndTheRedBeforeIt();
everyRedJobOfAPartIsNamed();
eachRedConclusionCountsAndNoOther();
onlyProvingRunsCount();
runsAreReadTenAtATimeAndOnlyWhileAPartIsOpen();
everyPageOfAJobListIsRead();
aMalformedAnswerIsRefused();
console.log('PASS job ledger: a part is proved or condemned only by the run that did it');
