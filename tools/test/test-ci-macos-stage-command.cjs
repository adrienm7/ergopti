// tools/test/test-ci-macos-stage-command.cjs

/**
 * ==============================================================================
 * MODULE: Mac Stage Receipt Command Tests
 * DESCRIPTION:
 * Runs each command the macOS lane calls on its stages (plan, select, admit,
 * record and verdict) and reads what it writes for the next job.
 *
 * ROOT CAUSE ENCODED:
 * The receipt rules had many tests and the command that applies them none, so
 * a job could admit, record or publish something else with every check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const roles = require('../ci/verdicts/macos-stage-roles.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const { admitted, complete, context, host, needsOf } = require('./fixtures/macos-stage-chain.cjs');
const { assertSilentImport } = require('./lib/silent-import.cjs');

const SCRIPT = require.resolve('../ci/verdicts/macos-stage-roles.cjs');
const printed = execFileSync(
	'python3',
	[`${rel('tools')}/diagnostics/macos/launch/macos_launch_gate.py`, '--print-matrix', 'ci'],
	{ cwd: REPO_ROOT, encoding: 'utf8' }
);
const real = { ...context, scenarios: JSON.parse(printed.trim().slice('scenarios='.length)) };
const run = complete(real);
const work = fs.mkdtempSync(path.join(os.tmpdir(), 'mac-stages-'));
const scratch = () => fs.mkdtempSync(path.join(work, 'case-'));

/**
 * Runs one command as a job of the run would.
 * @param {object} [options] env overrides; platform and arch plant a Mac, whose
 *   sw_vers answers productVersion.
 */
function command(args, { env = {}, platform, arch = 'arm64', productVersion = '15.1' } = {}) {
	const folder = scratch();
	const output = path.join(folder, 'output');
	fs.writeFileSync(output, '');
	const stub = path.join(folder, 'mac.cjs');
	fs.writeFileSync(
		stub,
		platform
			? `Object.defineProperty(process, 'platform', { value: ${JSON.stringify(platform)} });
Object.defineProperty(process, 'arch', { value: ${JSON.stringify(arch)} });
const childProcess = require('node:child_process');
const real = childProcess.execFileSync;
childProcess.execFileSync = (command, ...rest) =>
	command === 'sw_vers'
		? rest[0].join() === '-productVersion' && rest[1].encoding === 'utf8'
			? ${JSON.stringify(productVersion + '\n')}
			: 'unread'
		: real(command, ...rest);
`
			: ''
	);
	const done = spawnSync(process.execPath, ['--require', stub, SCRIPT, ...args], {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		env: {
			...process.env,
			ERGOPTI_DEV_RELEASE_RELEASE: 'false',
			MACOS_STAGE_COMPLETE: 'false',
			GITHUB_SHA: real.source_sha,
			GITHUB_RUN_ID: real.run_id,
			GITHUB_RUN_ATTEMPT: '1',
			GITHUB_EVENT_NAME: real.event_name,
			GITHUB_OUTPUT: output,
			...env
		}
	});
	return { ...done, output: fs.readFileSync(output, 'utf8') };
}

/** Only a complete manual run adds the slow cells, and every run says which it is. */
function aNarrowedManualRunLeavesTheSlowCellsOut() {
	const manual = (complete) =>
		command(['plan', 'e2e'], {
			env: { GITHUB_EVENT_NAME: 'workflow_dispatch', MACOS_STAGE_COMPLETE: complete }
		});
	assert.match(manual('true').output, /Lease silence/);
	const narrowed = manual('false');
	assert.equal(narrowed.status, 0, narrowed.stderr);
	assert.doesNotMatch(narrowed.output, /Lease silence|Archive update controls/);
	assert.equal(manual('').status, 1, 'an unknown completeness is refused');
	// The lane receives the answer of the plan, as the two others do.
	const workflow = (name) =>
		require('yaml').parse(
			fs.readFileSync(path.join(REPO_ROOT, rel('github.workflows', name)), 'utf8')
		);
	assert.equal(
		workflow('ci.yml').jobs.macos.with.complete,
		"${{ needs.validate.outputs.complete == 'true' }}"
	);
	const lane = workflow('ci-macos.yml');
	assert.equal(lane.on.workflow_call.inputs.complete.required, true);
	assert.equal(lane.env.MACOS_STAGE_COMPLETE, '${{ inputs.complete }}');
}

function thePlanWritesEveryJobsLots() {
	for (const stage of ['e2e', 'testbuild']) {
		// Only the launch plan reads the scenarios the build handed over.
		const env =
			stage === 'testbuild' ? { MACOS_LAUNCH_SCENARIOS: JSON.stringify(real.scenarios) } : {};
		const done = command(['plan', stage], { env });
		assert.equal(done.status, 0, done.stderr);
		const displayed = roles.displayPlan(stage, real);
		const matrices = roles.jobMatrices(stage, real);
		const jobs = [
			...roles.STAGE_JOBS[stage],
			...roles.STAGE_JOBS[stage].map((job) => roles.APPLE_JOBS[job])
		].filter(Boolean);
		const expected = jobs.map(
			(job) => `${roles.matrixOutput(stage, job)}=${JSON.stringify(matrices[job])}\n`
		);
		assert.equal(
			done.output,
			`${expected.join('')}${stage}_metadata=${JSON.stringify(displayed.metadata)}\n`
		);
	}
	for (const release of ['yes', ''])
		assert.equal(
			command(['plan', 'e2e'], { env: { ERGOPTI_DEV_RELEASE_RELEASE: release } }).status,
			1,
			release
		);
	const published = command(['plan', 'e2e'], {
		env: {
			ERGOPTI_DEV_RELEASE_RELEASE: 'true',
			MACOS_STAGE_COMPLETE: 'true',
			GITHUB_EVENT_NAME: 'workflow_dispatch'
		}
	});
	// A release launches the scenarios of its own profile, which the build hands over.
	const profile = execFileSync(
		'python3',
		[`${rel('tools')}/diagnostics/macos/launch/macos_launch_gate.py`, '--print-matrix', 'release'],
		{ cwd: REPO_ROOT, encoding: 'utf8' }
	);
	const launched = command(['plan', 'testbuild'], {
		env: {
			ERGOPTI_DEV_RELEASE_RELEASE: 'true',
			MACOS_LAUNCH_SCENARIOS: profile.trim().slice('scenarios='.length)
		}
	});
	assert.equal(launched.status, 0, launched.stderr);
	// A release adds no manual cell, whoever started it.
	assert.equal(published.status, 0, published.stderr);
	assert.doesNotMatch(published.output, /Lease silence/);
	for (const [args, env] of [
		[['plan', 'testbuild'], { MACOS_LAUNCH_SCENARIOS: '["other"]' }],
		[['plan', 'unit'], {}],
		[['plan', 'e2e', 'more'], {}],
		[['other', 'e2e'], {}]
	]) {
		const refused = command(args, { env });
		assert.equal(refused.status, 1, args.join(' '));
		assert.equal(refused.output, '');
	}
}

function aUnitCellIsSelectedByItsLot() {
	const displayed = roles.displayPlan('unit', real);
	const [lot] = displayed.matrix.lot;
	const done = command(['select', 'unit'], { env: { MACOS_STAGE_LOT: lot } });
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.output, `cell=${JSON.stringify(displayed.metadata[lot])}\n`);
	for (const args of [
		['select', 'e2e'],
		['select', 'unit', 'more']
	])
		assert.equal(command(args, { env: { MACOS_STAGE_LOT: lot } }).status, 1, args.join(' '));
}

/** Writes the receipts of some stages as downloaded artifacts. */
function artifacts(receipts) {
	const directory = path.join(scratch(), 'receipts');
	fs.mkdirSync(directory);
	receipts.forEach((receipt, index) => {
		const folder = path.join(directory, String(index));
		fs.mkdirSync(folder);
		fs.writeFileSync(path.join(folder, 'receipt.json'), `${JSON.stringify(receipt, null, 2)}\n`);
	});
	return directory;
}

/** The environment of the job that admits one cell of a stage. */
function admission(stage, cell, more = {}) {
	const single = ['integration', 'build'].includes(stage);
	const displayed = single ? null : roles.displayPlan(stage, real);
	const lot = single ? '' : roles.humanLot(stage, cell);
	const job = single ? roles.STAGE_JOBS[stage][0] : roles.jobOf(stage, cell, real);
	// Every job of the predecessor stages, then those of its own stage it needs.
	const needed = [
		...roles.PREDECESSORS[stage].flatMap((each) => roles.STAGE_JOBS[each]),
		...(roles.JOB_NEEDS[job] ?? [])
	];
	const needs = Object.fromEntries(needed.map((name) => [name, { result: 'success' }]));
	return {
		GITHUB_JOB: job,
		MACOS_STAGE_LOT: lot,
		MACOS_STAGE_METADATA: single ? '' : JSON.stringify(displayed.metadata),
		MACOS_STAGE_NEEDS: JSON.stringify(needs),
		...more
	};
}

const priorOf = (stage) => roles.PREDECESSORS[stage].flatMap((each) => run.all[each]);

function aCellAdmitsItsPredecessors() {
	for (const stage of ['integration', 'e2e']) {
		const [cell] = roles.plan(stage, real);
		const output = path.join(scratch(), 'deep', 'prior.json');
		const done = command(['admit', stage, artifacts(priorOf(stage)), output], {
			env: admission(stage, cell)
		});
		assert.equal(done.status, 0, done.stderr);
		assert.equal(done.output, 'proven=true\n');
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`${JSON.stringify(admitted(stage, run.all, real), null, 2)}\n`
		);
		const again = command(['admit', stage, artifacts(priorOf(stage)), output], {
			env: admission(stage, cell)
		});
		assert.notEqual(again.status, 0, 'a proof already written is not replaced');
		const elsewhere = command(['admit', stage, artifacts(priorOf(stage)), output], {
			env: admission(stage, cell, { GITHUB_JOB: 'another' })
		});
		assert.match(elsewhere.stderr, /The lot runs in another job of its stage/);
		assert.equal(elsewhere.output, '');
	}
	assert.equal(command(['admit', 'e2e', 'a'], { env: {} }).status, 1);
}

/** A job of a run that publishes nothing still builds after a red, and says so. */
function aBrokenChainHandsNoProof() {
	const needs = needsOf('build');
	const [job] = Object.keys(needs);
	needs[job] = { result: 'failure' };
	const output = path.join(scratch(), 'prior.json');
	const [cell] = roles.plan('build', real);
	const done = command(['admit', 'build', artifacts([]), output], {
		env: admission('build', cell, { MACOS_STAGE_NEEDS: JSON.stringify(needs) })
	});
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.output, 'proven=false\n');
	assert.ok(!fs.existsSync(output));
	assert.equal(
		done.stdout,
		`::warning::${job} ended as failure: this job only shows whether the application ` +
			'installs and starts, and the lane stays red.\n'
	);
}

/** On a Mac the cell must run on the macOS version its names state. */
function aMacCellConfirmsItsVersion() {
	const output = () => path.join(scratch(), 'prior.json');
	for (const [stage, cell] of [
		['integration', roles.plan('integration', real)[0]],
		['e2e', roles.plan('e2e', real).find(({ architecture }) => architecture === 'amd64')]
	]) {
		const args = ['admit', stage, artifacts(priorOf(stage)), output()];
		const env = admission(stage, cell);
		const right = command(args, { env, platform: 'darwin' });
		if (cell.runner === 'ubuntu-latest') {
			assert.notEqual(right.status, 0, 'a stubbed cell is no Mac');
			continue;
		}
		assert.equal(right.status, 0, right.stderr);
		const wrong = command([...args.slice(0, 3), output()], {
			env,
			platform: 'darwin',
			productVersion: '14.0'
		});
		assert.match(wrong.stderr, /The runner is not the macOS 15 its names state/);
	}
	const [build] = roles.plan('build', real);
	const args = ['admit', 'build', artifacts(priorOf('build')), output()];
	const env = admission('build', build);
	const right = command(args, { env, platform: 'darwin', productVersion: '26.0' });
	assert.equal(right.status, 0, right.stderr);
	const extra = command([...args.slice(0, 3), output(), 'more'], { env });
	assert.equal(extra.status, 1);
	assert.equal(extra.output, '');
}

function aLaunchCellRecordsItsResult() {
	const [cell] = roles.plan('testbuild', real);
	const prior = admitted('testbuild', run.all, real);
	const folder = scratch();
	const input = path.join(folder, 'prior.json');
	fs.writeFileSync(input, `${JSON.stringify(prior, null, 2)}\n`);
	const output = path.join(folder, 'receipt.json');
	const env = {
		MACOS_STAGE_CELL: JSON.stringify(cell),
		MACOS_STAGE_RESULT: 'success',
		MACOS_STAGE_LOT: roles.humanLot('testbuild', cell),
		MACOS_STAGE_METADATA: JSON.stringify(roles.displayPlan('testbuild', real).metadata)
	};
	const machine = host(cell);
	const options = { platform: machine.os, arch: machine.architecture, env };
	const args = ['record', 'testbuild', input, output];
	const done = command(args, options);
	assert.equal(done.status, 0, done.stderr);
	assert.equal(JSON.parse(fs.readFileSync(output, 'utf8')).stage, 'testbuild');
	const extra = command([...args.slice(0, 3), path.join(folder, 'two.json'), 'x'], options);
	assert.equal(extra.status, 1);
	assert.ok(!fs.existsSync(path.join(folder, 'two.json')));
}

function aCellRecordsItsResult() {
	for (const stage of ['unit', 'integration', 'e2e']) {
		const cell =
			stage === 'e2e'
				? roles.plan(stage, real).find(({ architecture }) => architecture === 'amd64')
				: roles.plan(stage, real)[0];
		const prior = stage === 'unit' ? { context: real, chain: [] } : admitted(stage, run.all, real);
		const folder = scratch();
		const input = stage === 'unit' ? '-' : path.join(folder, 'prior.json');
		if (input !== '-') fs.writeFileSync(input, `${JSON.stringify(prior, null, 2)}\n`);
		const output = path.join(folder, 'receipt', 'receipt.json');
		const single = stage === 'integration';
		const machine = host(cell);
		const done = command(['record', stage, input, output], {
			platform: machine.os,
			arch: machine.architecture,
			env: {
				MACOS_STAGE_CELL: JSON.stringify(cell),
				MACOS_STAGE_RESULT: 'success',
				MACOS_STAGE_LOT: single ? '' : roles.humanLot(stage, cell),
				MACOS_STAGE_METADATA: single ? '' : JSON.stringify(roles.displayPlan(stage, real).metadata)
			}
		});
		assert.equal(done.status, 0, done.stderr);
		const receipt = roles.record(stage, cell, 'success', prior, real, machine, 1);
		assert.equal(fs.readFileSync(output, 'utf8'), `${JSON.stringify(receipt, null, 2)}\n`);
	}
	assert.equal(command(['record', 'unit', '-'], { env: {} }).status, 1);
}

function theVerdictProvesTheFiveStages() {
	const done = command(['verdict', artifacts(run.all.testbuild)], {
		env: {
			MACOS_STAGE_NEEDS: JSON.stringify(
				Object.fromEntries(roles.STAGE_JOBS.testbuild.map((job) => [job, { result: 'success' }]))
			)
		}
	});
	assert.equal(done.status, 0, done.stderr);
	const proof = roles.union('testbuild', run.all.testbuild, 'success', real, 1);
	assert.equal(done.output, `needs=${JSON.stringify(roles.legacyNeeds(proof, real))}\n`);
	const green = {
		MACOS_STAGE_NEEDS: JSON.stringify(
			Object.fromEntries(roles.STAGE_JOBS.testbuild.map((job) => [job, { result: 'success' }]))
		)
	};
	for (const args of [
		['verdict', artifacts(run.all.testbuild), 'more'],
		['other', artifacts(run.all.testbuild)]
	]) {
		const refused = command(args, { env: green });
		assert.equal(refused.status, 1, args.join(' '));
		assert.equal(refused.output, '');
	}
	const needs = { MACOS_STAGE_NEEDS: '{"launch":{"result":"failure"}}' };
	assert.equal(command(['verdict', artifacts(run.all.testbuild)], { env: needs }).status, 1);
	assert.equal(command(['verdict'], { env: {} }).status, 1);
}

try {
	aNarrowedManualRunLeavesTheSlowCellsOut();
	thePlanWritesEveryJobsLots();
	aUnitCellIsSelectedByItsLot();
	aCellAdmitsItsPredecessors();
	aBrokenChainHandsNoProof();
	aMacCellConfirmsItsVersion();
	aCellRecordsItsResult();
	aLaunchCellRecordsItsResult();
	theVerdictProvesTheFiveStages();
	assertSilentImport(SCRIPT);
	console.log('PASS Mac stage commands: each writes exactly what the next job reads');
} finally {
	fs.rmSync(work, { recursive: true, force: true });
}
