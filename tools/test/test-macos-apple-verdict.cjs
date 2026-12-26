// tools/test/test-macos-apple-verdict.cjs

/**
 * ============================================================================
 * MODULE: Apple Silicon Verdict Tests
 * DESCRIPTION:
 * A run that publishes nothing keeps its Apple silicon cells beside its stages:
 * these checks prove that such a cell never holds nor fills a stage, that its
 * verdict tells a failure, red everywhere, from a Mac GitHub never gave, which is
 * shown as such and turns main alone red.
 * ============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawn } = require('node:child_process');
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const roles = require('../ci/macos-stage-roles.cjs');
const {
	isRed,
	judge,
	lastProven,
	report,
	withLastProof
} = require('../ci/macos-apple-verdict.cjs');
const { admitted, complete, context, host } = require('./fixtures/macos-stage-chain.cjs');
const { toleranceOf } = require('./fixtures/macos-stage-source.cjs');

const clone = (value) => structuredClone(value);
const { all } = complete();
/** The receipts of every Apple silicon cell of a green run. */
const apple = ['e2e', 'testbuild'].flatMap((stage) => {
	const prior = admitted(stage, all);
	return roles
		.applePlan(stage, context)
		.map((cell) => roles.record(stage, cell, 'success', prior, context, host(cell), 1));
});
const lotOf = (receipt) => roles.humanLot(receipt.stage, receipt.cell);
const jobFor = (receipt, steps) => ({ name: `macOS / Stage (${lotOf(receipt)})`, steps });
const everyJob = apple.map((receipt) => jobFor(receipt, [{}]));
const states = (rows) => Object.fromEntries(rows.map(({ lot, state }) => [lot, state]));
const allProven = Object.fromEntries(apple.map((receipt) => [lotOf(receipt), 'proven']));
const of = (role) => apple.find(({ cell }) => cell.role === role);

// ==============================================
// ==============================================
// ======= 1/ They Neither Hold Nor Fill =======
// ==============================================
// ==============================================

const workflow = YAML.parse(
	fs.readFileSync(path.join(REPO_ROOT, rel('github.workflows'), 'ci-macos.yml'), 'utf8')
);
const beside = Object.values(roles.APPLE_JOBS);
for (const [id, job] of Object.entries(workflow.jobs))
	if (!beside.includes(id) && id !== 'apple-ok') {
		assert.ok(!(job.needs ?? []).some((need) => beside.includes(need)), `${id} waits for none`);
		assert.equal(String(job['continue-on-error'] ?? null), String(toleranceOf(id)), id);
	}
// Only the failures that verdict judges turn the run red.
assert.equal(workflow.jobs['apple-ok']['continue-on-error'], undefined);
for (const [own, other] of Object.entries(roles.APPLE_JOBS)) {
	assert.equal(
		workflow.jobs[other].steps,
		workflow.jobs[own].steps,
		`${other} runs the same steps`
	);
	assert.equal(workflow.jobs[other].name, workflow.jobs[own].name, 'cells are found by lot');
	assert.equal(workflow.jobs[other].if, workflow.jobs[own].if, 'in a release as in any run');
	assert.equal(workflow.jobs[other]['continue-on-error'], true);
}
// A late or red Apple silicon receipt changes no admission and no proof.
for (const extra of [apple, apple.map((receipt) => ({ ...receipt, result: 'failure' }))]) {
	const joined = Object.fromEntries(
		roles.STAGES.map((stage) => [
			stage,
			[...all[stage], ...extra.filter((receipt) => receipt.stage === stage)]
		])
	);
	assert.deepEqual(admitted('build', joined), admitted('build', all));
}
// A release runs the same cells at the same places.
const release = { ...context, release: true };
for (const stage of roles.STAGES)
	for (const plan of ['plan', 'applePlan'])
		assert.deepEqual(roles[plan](stage, release), roles[plan](stage, context), `${plan} ${stage}`);

// =================================
// =================================
// ======= 2/ What Each Did =======
// =================================
// =================================

assert.deepEqual(states(judge(apple, everyJob, context)), allProven);
// The stage receipts of the same run are none of its business.
assert.deepEqual(states(judge([...all.e2e, ...apple], everyJob, context)), allProven);

const canvas = of('tooltip-canvas');
const others = apple.filter((receipt) => receipt !== canvas);
const judged = (receipts, jobs, lot = lotOf(canvas)) =>
	judge(receipts, jobs, context).find((row) => row.lot === lot);
assert.deepEqual(judged([...others, { ...canvas, result: 'failure' }], everyJob).state, 'failed');
assert.equal(judged(others, everyJob).reason, 'it ran and left no receipt');
assert.equal(judged(others, everyJob).state, 'failed');
// Only the job of the cell's own lot says what the cell did.
assert.equal(
	judged(others, [jobFor(of('managed-ollama-build'), [{}])]).reason,
	'an earlier job did not deliver'
);
assert.deepEqual(judged(others, [jobFor(canvas, [])]), {
	lot: lotOf(canvas),
	stage: 'e2e',
	cell: canvas.cell,
	state: 'unproven',
	reason: 'GitHub never started it'
});
assert.equal(judged(others, []).state, 'unproven', 'an earlier job did not deliver');

// The receiver of a build nobody ran is red, and says nothing of the code; with
// that build done, its red is one.
const build = of('managed-ollama-build');
const receiver = of('managed-ollama-native');
const refused = apple
	.filter((receipt) => receipt !== receiver)
	.concat({ ...receiver, result: 'failure' });
const receiverState = (receipts, jobs) => judged(receipts, jobs, lotOf(receiver)).state;
assert.equal(receiverState(refused, everyJob), 'failed');
assert.equal(
	judged(
		refused.filter((receipt) => receipt !== build),
		[jobFor(build, [])],
		lotOf(receiver)
	).reason,
	'the build it receives never ran'
);
assert.equal(
	receiverState(
		refused.filter((receipt) => receipt !== build),
		[jobFor(build, [])]
	),
	'unproven'
);

// A receipt this run could not have recorded refuses the verdict.
for (const change of [
	(receipt) => (receipt.context.run_id = '99'),
	(receipt) => (receipt.cell.timeout_minutes += 1),
	(receipt) => (receipt.host.architecture = 'x64'),
	(receipt) => receipt.prior.pop(),
	(receipt) => (receipt.result = 'skipped')
]) {
	const forged = clone(canvas);
	change(forged);
	assert.throws(() => judge([...others, forged], everyJob, context));
}
assert.throws(() => judge([...apple, clone(canvas)], everyJob, context), /Duplicate/);

const text = report(judge(others, [jobFor(canvas, [])], context));
assert.match(
	text,
	/### Not proven on Apple silicon\n\n- Tooltip canvas [^\n]+: GitHub never started/
);
assert.match(text, /### Proven\n\n- Managed Ollama build/);
assert.doesNotMatch(text, /### Failed/);
// The whole report a maintainer reads: a section per state, the proven without a reason.
const row = (lot, state, reason) => ({ lot, state, reason });
assert.equal(
	report([row('A', 'proven', 'success'), row('B', 'failed', 'failure'), row('C', 'unproven', 'r')]),
	'## Apple silicon\n\n### Failed\n\n- B: failure\n\n### Not proven on Apple silicon\n\n- C: r\n\n' +
		'### Proven\n\n- A\n'
);
assert.equal(report([]), '## Apple silicon\n');

// =========================================
// =========================================
// ======= 3/ What Turns The Run Red =======
// =========================================
// =========================================

// A run that publishes needs macOS 15 on both processors, and never waits for macOS 26
// on Apple silicon; a cell that ran and failed is red everywhere.
const rowsWithout = (isMissing) =>
	judge(
		apple.filter((receipt) => !isMissing(receipt)),
		apple.filter(isMissing).map((receipt) => jobFor(receipt, [])),
		context
	);
const onMacos26 = ({ cell }) => cell.runner === 'macos-latest';
assert.equal(apple.filter(onMacos26).length, 2, 'the probes and one launch lot');
for (const isStrict of [false, true]) {
	assert.equal(isRed(rowsWithout(onMacos26), isStrict), false, 'no macOS 26 Mac');
	assert.equal(isRed(judge(apple, everyJob, context), isStrict), false, 'all proven');
	for (const receipt of apple) {
		const lone = (one) => one === receipt;
		const row = rowsWithout(lone).find(({ lot }) => lot === lotOf(receipt));
		assert.equal(row.state, 'unproven');
		assert.equal(isRed(rowsWithout(lone), isStrict), isStrict && !onMacos26(receipt), row.lot);
		assert.equal(isRed([{ ...row, state: 'failed' }], isStrict), true, `${row.lot} failed`);
	}
}

const scenarios = JSON.parse(
	execFileSync(
		'python3',
		[rel('tools') + '/diagnostics/macos_launch_gate.py', '--print-matrix', 'ci'],
		{
			cwd: REPO_ROOT,
			encoding: 'utf8'
		}
	).slice('scenarios='.length)
);
const real = { ...context, scenarios };
const run = complete(real);
const prior = admitted('e2e', run.all, real);
// The runs GitHub lists before this one, the newest first, then this one.
const EARLIER_RUNS = [
	{ id: Number(real.run_id), created_at: '2026-12-24T09:00:00Z' },
	{ id: 7, created_at: '2026-12-23T09:00:00Z' },
	{ id: 6, created_at: '2026-12-20T09:00:00Z' }
];
/** Runs the verdict's own command on the receipts of the E2E cells. */
async function verdict(
	kept,
	jobs,
	{ branch = 'dev', result = 'success', stage = 'e2e', receipts = true, args } = {}
) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-apple-verdict-'));
	const answers = {
		[`/actions/runs/${real.run_id}/jobs`]: { jobs },
		'/actions/workflows/ci.yml/runs': { workflow_runs: EARLIER_RUNS },
		'/actions/runs/7/jobs': { jobs: [] },
		'/actions/runs/6/jobs': {
			jobs: [{ id: 1, name: `macOS / E2E tests (${lotOf(canvas)})`, conclusion: 'success' }]
		}
	};
	const asked = [];
	const server = http.createServer(({ url }, response) => {
		asked.push(url);
		const [route] = url.split('?');
		response.end(JSON.stringify(answers[route.slice('/repos/owner/repository'.length)]));
	});
	await new Promise((done) => server.listen(0, '127.0.0.1', done));
	try {
		if (receipts) fs.mkdirSync(path.join(scratch, 'receipts'));
		for (const [index, cell] of roles.applePlan(stage, real).entries()) {
			if (!receipts || !kept(cell)) continue;
			const chain = admitted(stage, run.all, real);
			const receipt = roles.record(stage, cell, result, chain, real, host(cell), 1);
			fs.mkdirSync(path.join(scratch, 'receipts', String(index)));
			fs.writeFileSync(
				path.join(scratch, 'receipts', String(index), 'receipt.json'),
				JSON.stringify(receipt, null, 2) + '\n'
			);
		}
		fs.mkdirSync(path.join(scratch, 'evidence'));
		const outputs = path.join(scratch, 'output.txt');
		fs.writeFileSync(outputs, '');
		return await new Promise((done) => {
			const child = spawn(
				process.execPath,
				[
					path.join(REPO_ROOT, rel('tools.ci', 'macos-apple-verdict.cjs')),
					...(args ?? [path.join(scratch, 'receipts'), path.join(scratch, 'evidence')])
				],
				{
					cwd: REPO_ROOT,
					env: {
						...process.env,
						ERGOPTI_DEV_RELEASE_RELEASE: 'false',
						GITHUB_SHA: real.source_sha,
						GITHUB_RUN_ID: real.run_id,
						GITHUB_EVENT_NAME: real.event_name,
						GITHUB_REPOSITORY: 'owner/repository',
						GITHUB_API_URL: `http://127.0.0.1:${server.address().port}`,
						GITHUB_TOKEN: 'none',
						GITHUB_REF_NAME: branch,
						GITHUB_OUTPUT: outputs,
						GITHUB_STEP_SUMMARY: path.join(scratch, 'summary.md')
					}
				}
			);
			let output = '';
			for (const stream of [child.stdout, child.stderr])
				stream.on('data', (chunk) => (output += chunk));
			child.on('close', (code) => {
				const summary = path.join(scratch, 'summary.md');
				done({
					code,
					output,
					asked,
					lots: fs.readFileSync(outputs, 'utf8'),
					summary: fs.existsSync(summary) ? fs.readFileSync(summary, 'utf8') : ''
				});
			});
		});
	} finally {
		server.close();
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

const ran = ({ role }) => role !== 'tooltip-canvas';

async function theCommandRefusesWhatItCannotProve() {
	const none = await verdict(ran, [], { receipts: false });
	assert.equal(none.code, 0, none.output);
	assert.match(none.lots, /^receipts=false$/m, 'no probe receipt, none to publish');
	for (const args of [[], ['only'], ['a', 'b', 'c']]) {
		const refused = await verdict(ran, [], { args });
		assert.equal(refused.code, 1);
		assert.match(refused.output, /\[FAIL\] Apple silicon verdict: Usage: <receipts> <evidence>/);
		assert.deepEqual(refused.asked, []);
	}
	// A launch recorded as passed with no evidence of it proves nothing.
	const cold = ({ role }) => role === 'cold-bootstrap-native';
	const unproved = await verdict(cold, [], { stage: 'testbuild' });
	assert.equal(unproved.code, 1, unproved.output);
	assert.match(unproved.output, /\[FAIL\] Apple silicon verdict: /);
	assert.doesNotMatch(unproved.output, /Cannot read properties/);
	assert.equal(unproved.lots, '');
}

async function theSearchStopsOnceEveryCellIsDated() {
	// With everything proven, nothing earlier is looked up, and the search stops
	// once each cell has its date.
	const proven = [{ lot: 'A', state: 'proven', reason: 'success' }];
	assert.equal(await withLastProof(proven, '/repos/owner/repository', '1'), proven);
	let reads = 0;
	await lastProven(
		['a'],
		[{ created_at: '2026-12-01' }, { created_at: '2026-11-01' }],
		async () => {
			reads += 1;
			return [{ name: 'x (a)', conclusion: 'success' }];
		}
	);
	assert.equal(reads, 1);
}

(async () => {
	const spared = await verdict(ran, []);
	assert.equal(spared.code, 0, spared.output);
	assert.match(
		spared.output,
		/::warning::Tooltip canvas [^\n]+ is not proven on Apple silicon: [^\n]+; last proven on 2026-12-20/
	);
	assert.match(spared.output, /- Installed app[^\n]+; not proven in the 30 runs before/);
	assert.match(
		spared.lots,
		/^unproven=Tooltip canvas [^\n]+; Installed app/m,
		'the red job names it'
	);
	assert.equal((await verdict(ran, [], { branch: 'main' })).code, 1, 'main needs macOS 15');
	const failed = await verdict(ran, [], { result: 'failure' });
	assert.equal(failed.code, 1, 'a cell that ran and failed is red everywhere');
	assert.match(failed.output, /::error::Managed Ollama [^\n]+ failed on Apple silicon/);
	// Only what was not proven is dated; a failure keeps its own reason.
	assert.match(
		failed.output,
		/::error::Managed Ollama build[^\n]+ failed on Apple silicon: failure\n/
	);
	assert.ok(spared.summary.startsWith('## Apple silicon\n'), 'the run summary holds the report');
	assert.match(spared.lots, /\nreceipts=true\n$/, 'the macOS 26 probes passed');
	const unprobed = await verdict(({ role }) => role !== 'launcher-native', []);
	assert.match(unprobed.lots, /\nreceipts=false\n$/, 'no probe receipt to publish');
	assert.doesNotMatch(spared.output, /::error::|::warning::Managed/);
	await theCommandRefusesWhatItCannotProve();
	await theSearchStopsOnceEveryCellIsDated();
	const lots = ['first', 'second', 'never'];
	const history = { 3: ['first'], 2: ['first', 'second'], 1: ['second'] };
	const read = [];
	const proofs = await lastProven(
		lots,
		[3, 2, 1].map((id) => ({ id, created_at: `2026-12-0${id}T00:00:00Z` })),
		async ({ id }) => {
			read.push(id);
			return [
				...history[id].map((lot) => ({ name: `a (${lot})`, conclusion: 'success' })),
				{ name: 'a (never)', conclusion: 'cancelled' }
			];
		}
	);
	assert.deepEqual(
		[...proofs],
		[
			['first', '2026-12-03'],
			['second', '2026-12-02']
		]
	);
	assert.deepEqual(read, [3, 2, 1], 'the search goes on for the cell nobody proved');
	console.log('PASS: Apple silicon cells hold no stage, and one no Mac ran is named, never green.');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
