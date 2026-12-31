// tools/test/test-ci-rerun-limits.cjs

/**
 * ==============================================================================
 * MODULE: Unstarted Job Re-run Limit Tests
 * DESCRIPTION:
 * Holds the numbers, the reasons a maintainer reads and the command of the wait
 * that runs again the jobs GitHub never started: how long it waits, what counts
 * as green, which job goes first and what it asks GitHub for.
 *
 * ROOT CAUSE ENCODED:
 * The decisions had tests, but their limits and the command itself had none.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { API_PAGE_SIZE } = require('../ci/runner/github-api-page.cjs');
const { rerunUnstarted, followRun, followAll } = require('../ci/verdicts/rerun-unstarted.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/verdicts/rerun-unstarted.cjs');
const PREFIX = '/repos/o/r';
const NEVER = 'The job was not acquired by Runner of type hosted even after multiple attempts';
const RUN = {
	id: 7,
	event: 'push',
	head_branch: 'a b',
	status: 'completed',
	conclusion: 'failure',
	run_attempt: 1,
	name: 'CI',
	html_url: 'u'
};
let ids = 100;
const job = (name, conclusion, more = {}) => ({
	id: ++ids,
	name,
	conclusion,
	steps: [{}],
	completed_at: '2026-12-23T09:00:00Z',
	...more
});
const missing = (name, at = '10:00:00') =>
	job(name, 'cancelled', { steps: [], completed_at: `2026-12-23T${at}Z`, why: NEVER });
const runsOf = (workflow, branch = 'a%20b') =>
	`${PREFIX}/actions/workflows/${workflow}/runs?branch=${branch}&event=push&per_page=30`;

/** Judges one planted run, keeping what was read, asked and written. */
async function judge(jobs, { run = {}, newer = [], answer } = {}) {
	const reads = [];
	const posts = [];
	let text = '';
	const read = (endpoint) => {
		reads.push(endpoint);
		if (endpoint === `${PREFIX}/actions/runs/7`) return { ...RUN, ...run };
		if (endpoint.includes('/workflows/')) return { workflow_runs: newer };
		if (endpoint.includes('/jobs?')) return answer ?? { jobs };
		const id = Number(endpoint.match(/check-runs\/(\d+)\/annotations/)[1]);
		const { why } = jobs.find((one) => one.id === id);
		return why ? [{ message: why }] : [];
	};
	const io = {
		read,
		post: (...call) => posts.push(call),
		summary: (line) => (text += line),
		pause: async () => {}
	};
	const kind = await rerunUnstarted({ repository: 'o/r', runId: '7' }, io);
	return { kind, posts, text, reads };
}

const summaryOf = (reason, ...sections) =>
	[
		'## Jobs GitHub never started',
		'',
		`CI run [7](u), attempt 1: ${reason}.`,
		...sections.flatMap(([title, ...jobs]) => [
			'',
			`${title}:`,
			'',
			...jobs.map((one) => `- ${one.name}`)
		]),
		''
	].join('\n');
const NEXT = 'Never started, their turn comes next';
const LEFT = 'Never started and not run again';

async function theSummaryGivesItsReason() {
	const mac = missing('macOS / a');
	const red = job('macOS / b', 'failure');
	const cases = [
		[{ run: { event: 'pull_request' } }, [mac], 'a pull request is never run again'],
		[{ run: { conclusion: 'cancelled' } }, [mac], 'the run ended as cancelled'],
		[{}, [job('macOS / c', 'failure')], 'every job got a runner and the code']
	];
	for (const [options, jobs, reason] of cases)
		assert.equal((await judge(jobs, options)).text, summaryOf(reason), reason);
	const newer = await judge([mac], { newer: [{ id: 8, conclusion: 'success' }] });
	assert.equal(newer.kind, 'failed-jobs', 'a complete run is not ended by a newer push');
	const beside = await judge([mac, red]);
	assert.equal(
		beside.text,
		summaryOf('1 job(s) ran and failed, and those are never run again', [LEFT, mac])
	);
	const all = await judge([mac]);
	assert.equal(all.text, summaryOf('no job of the run failed on its own', ['Run again', mac]));
	const shown = await judge([mac], { run: { conclusion: 'success' } });
	assert.equal(
		shown.text,
		summaryOf('only Macs GitHub did not have are missing', ['Run again', mac])
	);
	// Every try spent: named, and left.
	const tried = missing('macOS / a', '10:00:00');
	const refusals = new Map([[tried.name, new Set(['1', '2', '3'])]]);
	let text = '';
	await rerunUnstarted(
		{ repository: 'o/r', runId: '7' },
		{
			read: (endpoint) => {
				if (endpoint === `${PREFIX}/actions/runs/7`) return RUN;
				if (endpoint.includes('/workflows/')) return { workflow_runs: [] };
				return endpoint.includes('/jobs?') ? { jobs: [tried] } : [{ message: NEVER }];
			},
			post: () => assert.fail('a spent job is asked again'),
			summary: (line) => (text += line),
			pause: async () => {}
		},
		refusals
	);
	assert.equal(text, summaryOf('every one was already run again 3 times', [LEFT, tried]));
}

async function whatCountsAsRed() {
	const mac = missing('macOS / a');
	const green = [job('macOS / s', 'skipped'), job('macOS / n', 'neutral')];
	assert.equal((await judge([mac, ...green])).kind, 'failed-jobs');
	// A job stopped after one step ran is not one GitHub never started.
	const started = missing('macOS / b');
	started.steps = [{}];
	assert.equal((await judge([started])).kind, 'none');
	// Nor is one a person stopped after its checkout failed: only a red job counts there.
	const stopped = job('macOS / c', 'cancelled', {
		steps: [{ name: 'Run actions/checkout@v4', conclusion: 'failure' }]
	});
	assert.equal((await judge([stopped])).kind, 'none');
	// Lanes are whole names: a red of « Lint » leaves « Linux » to be asked for.
	const linux = missing('Linux / a');
	assert.equal((await judge([linux, job('Lint / b', 'failure')])).kind, 'job');
	// Among equals the first GitHub refused goes first.
	const later = missing('macOS / later', '11:00:00');
	const sooner = missing('macOS / sooner', '10:30:00');
	const first = await judge([later, sooner, job('Windows / x', 'failure')]);
	assert.deepEqual(first.posts, [[`${PREFIX}/actions/jobs/${sooner.id}/rerun`]]);
	assert.ok(first.text.includes(`${NEXT}:\n\n- macOS / later`));
}

async function everyReadIsOfTheRun() {
	const mac = missing('macOS / a');
	const seen = await judge([mac]);
	assert.deepEqual(seen.reads, [
		`${PREFIX}/actions/runs/7`,
		`${PREFIX}/actions/runs/7/jobs?filter=latest&per_page=${API_PAGE_SIZE}&page=1`,
		runsOf('ci.yml'),
		`${PREFIX}/check-runs/${mac.id}/annotations`
	]);
	await assert.rejects(judge([mac], { answer: {} }), /The job listing is malformed\./);
}

async function theTriedJobGoesLast() {
	const tried = missing('macOS / tried', '10:00:00');
	const fresh = missing('macOS / fresh', '11:00:00');
	const refusals = new Map([[tried.name, new Set(['before', tried.completed_at])]]);
	const posts = [];
	await rerunUnstarted(
		{ repository: 'o/r', runId: '7' },
		{
			read: (endpoint) => {
				if (endpoint === `${PREFIX}/actions/runs/7`) return RUN;
				if (endpoint.includes('/workflows/')) return { workflow_runs: [] };
				return endpoint.includes('/jobs?')
					? { jobs: [tried, fresh, job('Windows / x', 'failure')] }
					: [{ message: NEVER }];
			},
			post: (endpoint) => posts.push(endpoint),
			summary: () => {},
			pause: async () => {}
		},
		refusals
	);
	assert.deepEqual(posts, [`${PREFIX}/actions/jobs/${fresh.id}/rerun`]);
}

/** A newer run of a workflow that not every push starts ends its wait, and says so. */
async function aNewerRunOfTheWorkflowEndsIt() {
	const mac = missing('macOS / a');
	let text = '';
	await rerunUnstarted(
		{ repository: 'o/r', runId: '7', workflow: 'macos-update-proof.yml', sha: 's' },
		{
			read: (endpoint) => {
				if (endpoint === `${PREFIX}/actions/runs/7`) return RUN;
				if (endpoint.includes('/ci.yml/runs?')) return { workflow_runs: [{ head_sha: 's' }] };
				if (endpoint.includes('/runs?'))
					return { workflow_runs: [{ id: 8, conclusion: 'success' }] };
				return endpoint.includes('/jobs?') ? { jobs: [mac] } : [{ message: NEVER }];
			},
			post: () => assert.fail('an older run is asked again'),
			summary: (line) => (text += line),
			pause: async () => {}
		}
	);
	assert.equal(text, summaryOf('a newer push has tested the same files', [LEFT, mac]));
}

/** A newer run on the branch is judged even at the same attempt number. */
async function aNewRunIsNotTheJudgedOne() {
	let posted = 0;
	const next = { ...RUN, id: 9, conclusion: 'success' };
	let pauses = 0;
	const count = await followRun(
		{ repository: 'o/r', runId: '7', sha: 's', branch: 'a b', workflow: 'macos-update-proof.yml' },
		{
			read: (endpoint) => {
				if (endpoint.includes('/ci.yml/runs?')) return { workflow_runs: [{ head_sha: 's' }] };
				if (endpoint.includes('/runs?')) return { workflow_runs: [posted ? next : RUN] };
				if (endpoint.includes('/jobs?')) return { jobs: posted ? [] : [missing('macOS / a')] };
				return endpoint.includes('/annotations') ? [{ message: NEVER }] : posted ? next : RUN;
			},
			post: () => (posted += 1),
			summary: () => {},
			sleep: async () => void (pauses += 1)
		}
	);
	assert.deepEqual([count, pauses], [1, 0]);
}

/** Follows one workflow over planted attempts, counting the pauses. */
async function follow({ workflow, attempts = [[]], status = 'completed', runAttempt }) {
	let pauses = 0;
	let attempt = 0;
	const run = () => ({
		...RUN,
		status,
		run_attempt: (runAttempt ?? 1) + attempt,
		conclusion: 'failure'
	});
	const asked = new Set();
	const io = {
		read: (endpoint) => {
			asked.add(endpoint);
			if (endpoint.includes('/ci.yml/runs?'))
				return { workflow_runs: [{ id: 99, head_sha: 'sha' }] };
			if (endpoint.includes('/runs?')) return { workflow_runs: attempts.length ? [run()] : [] };
			if (endpoint.includes('/jobs?')) return { jobs: attempts[attempt] };
			if (endpoint.includes('/annotations')) return [{ message: NEVER }];
			return run();
		},
		post: () => (attempt += 1),
		summary: () => {},
		sleep: async () => void (pauses += 1)
	};
	const target = { repository: 'o/r', runId: '7', sha: 'sha', branch: 'a b', workflow };
	const said = [];
	io.summary = (text) => said.push(text);
	return { count: await followRun(target, io), pauses, asked, said };
}

async function theWaitsAreBounded() {
	const none = await follow({ workflow: 'macos-update-proof.yml', attempts: [] });
	assert.deepEqual([none.count, none.pauses], [0, 10]);
	assert.ok(none.asked.has(runsOf('macos-update-proof.yml')), [...none.asked].join());
	assert.deepEqual(none.said, ['macos-update-proof.yml: no run to follow.\n']);
	const complete = await follow({ attempts: [[]] });
	const [waited] = complete.asked;
	assert.equal(waited, `${PREFIX}/actions/runs/7`, 'the complete run is waited for by its id');
	const second = await follow({
		workflow: 'remap-runtime-build.yml',
		attempts: [[missing('macOS / a')], []],
		runAttempt: 2
	});
	assert.equal(second.pauses, 15, 'a second try waits half an hour');
	const asked = [];
	await assert.rejects(
		followAll(
			{ repository: 'o/r', runId: '7' },
			{
				read: (endpoint) => {
					if (asked.push(endpoint) === 1) return { head_sha: 's', head_branch: 'dev' };
					throw new Error('unreadable');
				},
				summary: () => {},
				sleep: async () => {}
			}
		),
		({ errors }) => errors.length === 3 && errors.every(({ message }) => message === 'unreadable')
	);
	assert.equal(asked[0], `${PREFIX}/actions/runs/7`);
	let stuck = 0;
	await assert.rejects(
		followRun(
			{ repository: 'o/r', runId: '7', sha: 's', branch: 'dev' },
			{
				read: () => ({ ...RUN, status: 'in_progress' }),
				sleep: async () => void (stuck += 1)
			}
		),
		/^Error: The run of ci\.yml did not end in time\.$/
	);
	assert.equal(stuck, 165);
	// Another workflow's first attempt is asked at once; a third one is still asked.
	const once = [[missing('macOS / a')], []];
	const first = await follow({ workflow: 'remap-runtime-build.yml', attempts: once });
	assert.deepEqual([first.count, first.pauses], [1, 0]);
	const third = await follow({
		workflow: 'remap-runtime-build.yml',
		attempts: once,
		runAttempt: 3
	});
	assert.equal(third.asked.has(runsOf('remap-runtime-build.yml')), true);
	assert.ok(third.pauses >= 15, String(third.pauses));
}

/** A queued push holds the place, whatever GitHub calls its wait. */
async function aQueuedPushKeepsItsPlace() {
	for (const status of ['pending', 'queued', 'waiting', 'requested']) {
		let pauses = 0;
		const mac = missing('macOS / a');
		const io = {
			read: (endpoint) => {
				if (endpoint === `${PREFIX}/actions/runs/7`) return RUN;
				if (endpoint.includes('/workflows/'))
					return { workflow_runs: [{ id: 8, status: pauses < 2 ? status : 'in_progress' }] };
				return endpoint.includes('/jobs?') ? { jobs: [mac] } : [{ message: NEVER }];
			},
			post: () => {},
			summary: () => {},
			pause: async () => void (pauses += 1)
		};
		await rerunUnstarted({ repository: 'o/r', runId: '7' }, io);
		assert.equal(pauses, 2, status);
	}
}

/** The command, its GitHub and its clock planted by a preload. */
function theCommandAsksGitHub() {
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'rerun-'));
	try {
		const log = path.join(work, 'log');
		const summary = path.join(work, 'summary.md');
		const stub = path.join(work, 'stub.cjs');
		const reader = require.resolve('../ci/runner/github-api-read.cjs');
		const note = `(line) => require('node:fs').appendFileSync(${JSON.stringify(log)}, line + '\\n')`;
		const posted = path.join(work, 'posted');
		// Once the re-run is asked, the run is green at its second attempt.
		const answer = `{ readGitHubApi: (endpoint) => {
			const asked = require('node:fs').existsSync(${JSON.stringify(posted)});
			if (endpoint.includes('/runs?')) return { workflow_runs: [] };
			if (endpoint.includes('/jobs?'))
				return { jobs: asked ? [] : [${JSON.stringify(missing('macOS / a'))}] };
			if (endpoint.includes('/annotations')) return [{ message: ${JSON.stringify(NEVER)} }];
			const run = ${JSON.stringify(RUN)};
			return asked ? { ...run, run_attempt: 2, conclusion: 'success' } : run;
		} }`;
		const source =
			preloadPatch([[reader, answer]]) +
			`require('node:child_process').execFileSync = (command, args, options) => {
	require('node:fs').writeFileSync(${JSON.stringify(posted)}, '');
	(${note})(JSON.stringify([command, args, options]));
};
global.setTimeout = (resolve, ms) => { (${note})('pause ' + ms); resolve(); };\n`;
		fs.writeFileSync(stub, source);
		const command = (env) =>
			spawnSync(process.execPath, ['--require', stub, SCRIPT], {
				encoding: 'utf8',
				env: { ...process.env, RUN_ID: '7', GITHUB_REPOSITORY: 'o/r', ...env }
			});
		const done = command({ GITHUB_STEP_SUMMARY: summary });
		assert.equal(done.status, 0, done.stderr);
		const lines = fs.readFileSync(log, 'utf8').split('\n').filter(Boolean);
		assert.deepEqual(JSON.parse(lines.find((line) => line.startsWith('['))), [
			'gh',
			['api', '--method', 'POST', `${PREFIX}/actions/runs/7/rerun-failed-jobs`],
			{ stdio: 'inherit' }
		]);
		assert.ok(lines.includes('pause 120000'), lines.join(' '));
		assert.ok(done.stdout.includes('## Jobs GitHub never started'), done.stdout);
		assert.ok(fs.readFileSync(summary, 'utf8').includes('## Jobs GitHub never started'));
		fs.rmSync(log);
		fs.rmSync(posted);
		const quiet = command({ GITHUB_STEP_SUMMARY: '' });
		assert.equal(quiet.status, 0, quiet.stderr);
		const nowhere = command({ GITHUB_REPOSITORY: '' });
		assert.equal(nowhere.status, 1);
		assert.match(nowhere.stderr, /Invalid repository\./);
		const refused = command({ RUN_ID: 'x' });
		assert.equal(refused.status, 1);
		assert.match(refused.stderr, /Invalid run id\./);
		assertSilentImport(SCRIPT);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

process.exitCode = 1;
(async () => {
	await theSummaryGivesItsReason();
	await whatCountsAsRed();
	await everyReadIsOfTheRun();
	await theTriedJobGoesLast();
	await aNewerRunOfTheWorkflowEndsIt();
	await aNewRunIsNotTheJudgedOne();
	await theWaitsAreBounded();
	await aQueuedPushKeepsItsPlace();
	theCommandAsksGitHub();
	console.log('PASS unstarted re-runs: their limits, their reasons and their command');
	process.exitCode = 0;
})().catch((error) => {
	console.error(error);
});
