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
const { judge, report } = require('../ci/macos-apple-verdict.cjs');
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
		assert.equal(job['continue-on-error'], toleranceOf(id) ?? undefined, `${id} spares nothing`);
	}
// Only the failures that verdict judges turn the run red; main spares nothing.
assert.equal(workflow.jobs['apple-ok']['continue-on-error'], undefined);
for (const [own, other] of Object.entries(roles.APPLE_JOBS)) {
	assert.equal(
		workflow.jobs[other].steps,
		workflow.jobs[own].steps,
		`${other} runs the same steps`
	);
	assert.equal(workflow.jobs[other].name, workflow.jobs[own].name, 'cells are found by lot');
	assert.match(workflow.jobs[other].if, /!inputs\.release/, 'a release keeps its cells in stage');
	assert.equal(workflow.jobs[other]['continue-on-error'], "${{ github.ref_name != 'main' }}");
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
const release = { ...context, release: true };
assert.deepEqual(
	['e2e', 'testbuild'].flatMap((stage) => roles.applePlan(stage, release)),
	[]
);
// Nothing left the lane: a release's cells are the two halves of a run's.
const keys = (cells) => cells.map(({ role, architecture }) => `${role}/${architecture}`);
const halves = [...roles.plan('e2e', context), ...roles.applePlan('e2e', context)];
assert.deepEqual(
	keys(halves).sort(),
	keys(roles.plan('e2e', release))
		.map((key) => key.replace('launcher-native/host', 'launcher-native/host_amd64'))
		.sort()
);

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
assert.deepEqual(judged(others, everyJob).state, 'failed', 'it ran and left no receipt');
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

// =========================================
// =========================================
// ======= 3/ What Turns The Run Red =======
// =========================================
// =========================================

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
/** Runs the verdict's own command on the receipts of the E2E cells. */
async function verdict(kept, jobs, { branch = 'dev', result = 'success' } = {}) {
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-apple-verdict-'));
	const server = http.createServer((_, response) => response.end(JSON.stringify({ jobs })));
	await new Promise((done) => server.listen(0, '127.0.0.1', done));
	try {
		fs.mkdirSync(path.join(scratch, 'receipts'));
		for (const [index, cell] of roles.applePlan('e2e', real).entries()) {
			if (!kept(cell)) continue;
			const receipt = roles.record('e2e', cell, result, prior, real, host(cell), 1);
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
					path.join(scratch, 'receipts'),
					path.join(scratch, 'evidence')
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
			child.on('close', (code) => done({ code, output, lots: fs.readFileSync(outputs, 'utf8') }));
		});
	} finally {
		server.close();
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

(async () => {
	const ran = ({ role }) => role !== 'tooltip-canvas';
	const spared = await verdict(ran, []);
	assert.equal(spared.code, 0, spared.output);
	assert.match(spared.output, /::warning::Tooltip canvas [^\n]+ is not proven on Apple silicon/);
	assert.match(
		spared.lots,
		/^unproven=Tooltip canvas [^\n]+; Installed app/m,
		'the red job names it'
	);
	assert.equal((await verdict(ran, [], { branch: 'main' })).code, 1, 'main spares nothing');
	const failed = await verdict(ran, [], { result: 'failure' });
	assert.equal(failed.code, 1, 'a cell that ran and failed is red everywhere');
	assert.match(failed.output, /::error::Managed Ollama [^\n]+ failed on Apple silicon/);
	console.log('PASS: Apple silicon cells hold no stage, and one no Mac ran is named, never green.');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
