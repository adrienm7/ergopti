// tools/test/test-macos-stage-roles.cjs
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const YAML = require('yaml');
const roles = require('../ci/verdicts/macos-stage-roles.cjs');
const appDirs = require('./lib/app-dirs.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
let controls = 0;
function check(name, body) {
	body();
	controls++;
	console.log('PASS macos-stage-roles: ' + name);
}
const { admitted, complete, context, host, needsOf } = require('./fixtures/macos-stage-chain.cjs');
const completed = complete();
check('exact six visible jobs with only their declared predecessor edges', () => {
	const workflow = YAML.parse(
		fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'), 'utf8')
	);
	const jobs = [
		'test-hs',
		'integration-hs',
		'e2e-ollama-build',
		'e2e-hs',
		'package-macos',
		'launch',
		...Object.values(roles.APPLE_JOBS),
		'macos-ok',
		'apple-ok',
		'apple-unproven',
		'macos-rows-ok'
	];
	assert.deepEqual(Object.keys(workflow.jobs), jobs);
	assert.deepEqual(
		roles.STAGES.flatMap((stage) => roles.STAGE_JOBS[stage]),
		jobs.slice(0, 6),
		'Every stage job, in workflow order'
	);
	const needs = {
		'test-hs': [],
		'integration-hs': ['test-hs'],
		// A matrix cell cannot need another cell: the cells that receive a
		// managed Ollama build need the job that builds it.
		'e2e-ollama-build': ['integration-hs'],
		'e2e-hs': ['integration-hs', 'e2e-ollama-build'],
		'package-macos': ['e2e-ollama-build', 'e2e-hs'],
		launch: ['package-macos'],
		// Beside the stages: no stage job, nor its verdict, needs one of these.
		'apple-ollama-build': ['integration-hs'],
		'apple-e2e': ['integration-hs', 'apple-ollama-build'],
		'apple-launch': ['package-macos'],
		'apple-ok': ['package-macos', ...Object.values(roles.APPLE_JOBS)],
		'apple-unproven': ['apple-ok'],
		'macos-ok': ['launch'],
		'macos-rows-ok': ['test-hs']
	};
	for (const stage of roles.STAGES)
		for (const own of roles.STAGE_JOBS[stage])
			for (const job of [own, roles.APPLE_JOBS[own]].filter(Boolean))
				assert.deepEqual(
					needs[job],
					[
						...roles.PREDECESSORS[stage].flatMap((name) => roles.STAGE_JOBS[name]),
						...(roles.JOB_NEEDS[job] ?? [])
					],
					'The workflow edges are the stage predecessors and the same-stage needs'
				);
	for (const id of jobs) {
		assert.deepEqual(workflow.jobs[id].needs || [], needs[id]);
		const ids = workflow.jobs[id].steps.filter((step) => step.id).map((step) => step.id);
		assert.equal(ids.length, new Set(ids).size, 'Merged roles must retain unique step IDs');
	}
	for (const id of ['e2e-ollama-build', 'e2e-hs', 'launch'])
		assert.equal(workflow.jobs[id].strategy['fail-fast'], false);
	// The Unit matrix is exactly the Lua runner's module groups, in order.
	assert.deepEqual(workflow.jobs['test-hs'].strategy, {
		'fail-fast': false,
		matrix: { lot: roles.unitGroups() }
	});
	assert.deepEqual(workflow.jobs['test-hs'].env, { MACOS_STAGE_LOT: '${{ matrix.lot }}' });
	assert.equal(
		workflow.jobs['package-macos'].outputs.scenarios,
		'${{ steps.profile.outputs.scenarios }}'
	);
	assert.equal(workflow.jobs['macos-ok'].if, 'always() && inputs.tail');
	const verifier = workflow.jobs['macos-ok'].steps.find(
		(step) => step.name === 'Verify mandatory jobs and launch scenarios'
	);
	assert.equal(verifier.env.NEEDS, '${{ steps.stage-verdict.outputs.needs }}');
	for (const id of ['integration-hs', 'e2e-ollama-build', 'e2e-hs', 'package-macos', 'launch']) {
		const steps = workflow.jobs[id].steps;
		assert.ok(
			steps
				.find((step) => step.id === 'stage-admission')
				.run.includes('macos-stage-roles.cjs admit')
		);
		for (const step of steps.filter((step) => step.if?.includes('matrix.role')))
			assert.ok(step.if.includes("steps.stage-admission.outcome == 'success'"));
	}
});
check('E2E includes every mandatory role and both managed architectures', () => {
	const described = (plan, release) =>
		roles[plan]('e2e', { ...context, release }).map((cell) => [
			cell.role,
			cell.runner,
			cell.scenario,
			cell.timeout_minutes
		]);
	const intel = [
		['e2e-hs', 'ubuntu-latest', '', 360],
		// The Intel chain takes the first runners: its build, its XCTest
		// cohorts and the runtime receiving that waits for the build.
		['managed-ollama-build', 'macos-15-intel', '', 60],
		['managed-ollama-native', 'macos-15-intel', 'xctest', 45],
		['managed-ollama-native', 'macos-15-intel', 'runtime', 60]
	];
	// The launcher XCTest and native probes of macOS 26, out of Build, run beside the
	// stages: Hammerspoon never answers on the Intel image.
	const apple = [
		['managed-ollama-build', 'macos-15', '', 60],
		['managed-ollama-native', 'macos-15', '', 60],
		['launcher-native', 'macos-latest', '', 30],
		['tooltip-canvas', 'macos-15', '', 10]
	];
	for (const release of [false, true]) {
		assert.deepEqual(described('plan', release), intel);
		assert.deepEqual(described('applePlan', release), apple, 'a release holds none either');
	}
	for (const [architecture, scenario] of [
		['arm64', 'runtime'],
		['arm64', 'xctest'],
		['amd64', 'other']
	])
		assert.throws(() => roles.roleLot('e2e', 'managed-ollama-native', architecture, scenario));
});
check('managed Ollama receivers need the job of the clean builds they receive', () => {
	// Run 44072500520: the Intel receiver, a cell of the same matrix as its
	// build, polled for a handoff that never arrived within its bound.
	const lotsOf = (cells) => {
		const lots = cells.map((cell) => roles.humanLot('e2e', cell));
		const builds = lots.filter((lot) => lot.startsWith('Managed Ollama build'));
		return [{ lot: builds }, { lot: lots.filter((lot) => !builds.includes(lot)) }];
	};
	for (const release of [false, true]) {
		const ctx = { ...context, release };
		const [builds, others] = lotsOf(roles.plan('e2e', ctx));
		const [appleBuilds, appleOthers] = lotsOf(roles.applePlan('e2e', ctx));
		assert.deepEqual(roles.jobMatrices('e2e', ctx), {
			'e2e-ollama-build': builds,
			'e2e-hs': others,
			'apple-ollama-build': appleBuilds,
			'apple-e2e': appleOthers
		});
	}
	assert.equal(roles.matrixOutput('e2e', 'e2e-hs'), 'e2e_matrix');
	assert.equal(roles.matrixOutput('e2e', 'e2e-ollama-build'), 'e2e_ollama_build_matrix');
	assert.equal(roles.matrixOutput('testbuild', 'launch'), 'testbuild_matrix');
	assert.throws(() => roles.matrixOutput('e2e', 'launch'), /Unknown stage job/);
	for (const cell of roles
		.plan('e2e', context)
		.filter((row) => row.role === 'managed-ollama-native')) {
		const build = roles
			.plan('e2e', context)
			.find((row) => row.role === 'managed-ollama-build' && row.architecture === cell.architecture);
		const [job, needed] = [cell, build].map((one) => roles.jobOf('e2e', one, context));
		assert.ok(roles.JOB_NEEDS[job].includes(needed));
	}
	const displayed = roles.displayPlan('e2e', context);
	const receiver = 'Managed Ollama (macOS 15, Intel)';
	const builder = 'Managed Ollama build (macOS 15, Intel)';
	assert.equal(roles.lotJob('e2e', receiver, displayed.metadata, context), 'e2e-hs');
	assert.equal(roles.lotJob('e2e', builder, displayed.metadata, context), 'e2e-ollama-build');
	assert.equal(roles.lotJob('build', undefined, undefined, context), 'package-macos');
	assert.throws(
		() => roles.lotJob('e2e', 'foreign', displayed.metadata, context),
		/Missing or foreign human lot/
	);
	const admit = (lot, needs) =>
		roles.admit('e2e', lot, displayed.metadata, needs, context, 1, () => completed.all.integration);
	const integration = { 'integration-hs': { result: 'success' } };
	assert.doesNotThrow(() => admit(builder, integration));
	assert.throws(
		() => admit(builder, { ...integration, 'e2e-ollama-build': { result: 'success' } }),
		/Closed stage/
	);
	assert.throws(() => admit(receiver, integration), /Closed stage/);
	// One result covers both architectures: one missing Apple silicon Mac used to
	// skip every E2E cell. A cell starts once the builds are over, « abandoned »
	// included (GitHub's word in run 51243710229), and admits its own build.
	for (const result of ['success', 'failure', 'cancelled', 'abandoned'])
		assert.doesNotThrow(() => admit(receiver, { ...integration, 'e2e-ollama-build': { result } }));
	for (const result of ['skipped', '', undefined])
		assert.throws(
			() => admit(receiver, { ...integration, 'e2e-ollama-build': { result } }),
			/was not asked for/
		);
	for (const result of ['failure', 'cancelled', 'skipped'])
		assert.throws(
			() =>
				admit(receiver, {
					'integration-hs': { result },
					'e2e-ollama-build': { result: 'success' }
				}),
			/Direct predecessor aggregate/
		);
	// The next stage still refuses while any build is missing.
	for (const result of ['failure', 'cancelled', 'abandoned'])
		assert.throws(
			() =>
				roles.aggregate({ 'e2e-ollama-build': { result }, 'e2e-hs': { result: 'success' } }, [
					'e2e'
				]),
			/Direct predecessor aggregate/
		);
	// Build admits every E2E job, the build job included.
	assert.throws(
		() => roles.aggregate({ 'e2e-hs': { result: 'success' } }, ['e2e']),
		/Closed stage/
	);
	const workflow = YAML.parse(
		fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'), 'utf8')
	);
	assert.equal(
		workflow.jobs['e2e-hs'].if,
		require('./fixtures/macos-stage-source.cjs').E2E_CONDITION
	);
	const start = require('./fixtures/lane-start-conditions.cjs');
	for (const id of ['package-macos', 'launch']) assert.equal(workflow.jobs[id].if, start[id], id);
	const built = (id) =>
		workflow.jobs[id].steps.filter((step) =>
			(step.if ?? '').includes("env.MACOS_STAGE_ROLE == 'managed-ollama-build'")
		);
	// The build itself is the shared build-managed-ollama action: one guarded
	// call, then the seal, the handoff and the evidence.
	assert.ok(built('e2e-ollama-build').length >= 4, 'The build job runs the build role');
	assert.equal(
		built('e2e-ollama-build')[0].uses,
		`./${repoPaths.rel('github')}/actions/build-managed-ollama`,
		'The build role runs the shared build action'
	);
	assert.deepEqual(built('e2e-hs'), [], 'The receiving job keeps no build step');
	assert.equal(
		workflow.jobs['e2e-ollama-build'].strategy.matrix,
		'${{ fromJSON(needs.integration-hs.outputs.e2e_ollama_build_matrix) }}'
	);
	assert.equal(
		workflow.jobs['integration-hs'].outputs.e2e_ollama_build_matrix,
		'${{ steps.stage-plan.outputs.e2e_ollama_build_matrix }}'
	);
	// Both jobs keep the static E2E name, so the handoff finds its cells by lot.
	assert.equal(workflow.jobs['e2e-ollama-build'].name, workflow.jobs['e2e-hs'].name);
});
/** The managed native steps one cell of each scenario actually runs. */
function managedNativeSteps(workflow) {
	const steps = workflow.jobs['e2e-hs'].steps.filter((step) =>
		(step.if ?? '').includes("env.MACOS_STAGE_ROLE == 'managed-ollama-native'")
	);
	const runs = (step, scenario) =>
		(scenario === '' || !step.if.includes("ARCHITECTURE == 'arm64'")) &&
		!(step.if ?? '').includes("env.MACOS_STAGE_SCENARIO != '" + scenario + "'");
	return { steps, runs };
}
function checkManagedNativeSplit(workflow) {
	const { steps, runs } = managedNativeSteps(workflow);
	assert.ok(steps.length > 30, 'the managed native role keeps its steps');
	const scenarios = [...roles.plan('e2e', context), ...roles.applePlan('e2e', context)]
		.filter((cell) => cell.role === 'managed-ollama-native')
		.map((cell) => cell.scenario);
	assert.deepEqual([...scenarios].sort(), ['', 'runtime', 'xctest']);
	const xctest = steps.filter((step) =>
		/\bswift test\b|run_logger_numeric_native\.sh/.test(step.run ?? '')
	);
	assert.ok(xctest.length >= 6, 'every XCTest cohort is found');
	for (const step of steps) {
		// Apple silicon has no scenario and runs every step of the role.
		assert.ok(runs(step, ''), step.name + ' must run in the Apple-silicon cell');
		if (step.if.includes("ARCHITECTURE == 'arm64'")) continue;
		assert.ok(runs(step, 'runtime') || runs(step, 'xctest'), step.name + ' must run on Intel');
	}
	for (const step of xctest) {
		assert.ok(!runs(step, 'runtime'), step.name + ' must leave the Intel runtime cell');
		assert.ok(runs(step, 'xctest'), step.name + ' must run in the Intel XCTest cell');
	}
	for (const name of [
		'Build the actual launcher native transport roles',
		'Receive and admit the clean native source asset from its build cell',
		'Receive actual native model create, pull, inference and retirement',
		'Receive actual independent managed HTTP native clients',
		'Upload qualified native inputs for the application catalogue'
	]) {
		const step = steps.find((candidate) => candidate.name === name);
		assert.ok(step && runs(step, 'runtime') && !runs(step, 'xctest'), name + ' is runtime only');
	}
	for (const step of steps.filter(
		(candidate) =>
			/actions\/upload-artifact/.test(candidate.uses ?? '') &&
			runs(candidate, 'runtime') &&
			runs(candidate, 'xctest')
	))
		assert.match(step.with.name, /env\.MACOS_STAGE_SCENARIO/, step.name + ' names its scenario');
}
check('the Intel managed native role splits XCTest from runtime without dropping a step', () => {
	const workflow = YAML.parse(
		fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'), 'utf8')
	);
	checkManagedNativeSplit(workflow);
	const sdk = 'Qualify actual SDK accepted-owner and deadline XCTest controls';
	const model = 'Receive actual native model create, pull, inference and retirement';
	const upload = 'Retain actual native producer, catalogue and receiving evidence';
	for (const [label, mutate] of [
		[
			'an XCTest cohort back in the runtime cell',
			(step) =>
				step.name === sdk &&
				(step.if = step.if.replace(" && (env.MACOS_STAGE_SCENARIO != 'runtime')", ''))
		],
		[
			'model receiving in the XCTest cell',
			(step) =>
				step.name === model &&
				(step.if = step.if.replace(" && env.MACOS_STAGE_SCENARIO != 'xctest'", ''))
		],
		[
			'a step skipped on Apple silicon',
			(step) => step.name === sdk && (step.if = step.if.replace("'runtime'", "''"))
		],
		[
			'one artifact name for both Intel cells',
			(step) =>
				step.name === upload &&
				(step.with.name = step.with.name.replace(
					"${{ env.MACOS_STAGE_SCENARIO && format('-{0}', env.MACOS_STAGE_SCENARIO) || '' }}",
					''
				))
		]
	]) {
		const mutated = structuredClone(workflow);
		const before = JSON.stringify(mutated);
		mutated.jobs['e2e-hs'].steps.forEach(mutate);
		assert.notEqual(JSON.stringify(mutated), before, label + ' must change the workflow');
		assert.throws(() => checkManagedNativeSplit(mutated), undefined, label);
	}
});
check('manual nonrelease retains Item36 and both lease cells', () => {
	const ctx = { ...context, event_name: 'workflow_dispatch' };
	assert.deepEqual(
		roles
			.displayPlan('e2e', ctx)
			.matrix.lot.filter((lot) => !roles.displayPlan('e2e', context).matrix.lot.includes(lot)),
		[
			'Lease silence (macOS 15, Intel)',
			'Archive update controls (macOS 26)',
			'Lease silence (macOS 15, Apple silicon)'
		]
	);
	assert.equal(complete(ctx).proof.chain[2].cells.length, 5);
});
check('release launch preserves both arches and every canonical supplied scenario', () => {
	const ctx = { ...context, release: true, event_name: 'workflow_dispatch' };
	const cells = (plan) =>
		roles[plan]('testbuild', ctx).map((cell) => [
			cell.role,
			cell.runner,
			cell.scenario,
			cell.timeout_minutes
		]);
	// Two lots per architecture: with the cold bootstrap, five jobs at once.
	assert.deepEqual(cells('plan'), [
		['launch', 'macos-15-intel', 'clean__karabiner_config', 16],
		['launch', 'macos-15-intel', 'upgraded', 11]
	]);
	// The last Apple silicon lot runs on macOS 26 and then receives the cold MLX
	// bootstrap, so its bound adds 45 minutes.
	assert.deepEqual(cells('applePlan'), [
		['launch', 'macos-15', 'clean__karabiner_config', 16],
		['launch', 'macos-latest', 'upgraded', 56],
		['cold-bootstrap-native', 'macos-15', '', 90]
	]);
	assert.equal(complete(ctx).proof.chain[4].cells.length, 2);
});
check('complete proof preserves original mandatory native verdict map', () => {
	const stages = ['test-hs', 'integration-hs', 'e2e-hs', 'package-macos', 'launch'];
	const release = { ...context, release: true };
	// It claims nothing of the roles its stages do not hold, in a release either.
	for (const ctx of [context, release])
		assert.deepEqual(
			roles.legacyNeeds(complete(ctx).proof, ctx),
			Object.fromEntries(
				[...stages, 'managed-ollama-native'].map((id) => [id, { result: 'success' }])
			)
		);
});
for (const stage of roles.STAGES) {
	for (const result of ['failure', 'cancelled', 'skipped', undefined])
		check(stage + ' aggregate ' + result + ' refuses before receipt access', () => {
			const receipts = new Proxy([], {
				get() {
					throw new Error('RECEIPT_ACCESSED');
				}
			});
			assert.throws(
				() => roles.union(stage, receipts, result, context, 1),
				/Direct predecessor aggregate/
			);
		});
	const refuse = (name, change, pattern) =>
		check(stage + ' ' + name, () => {
			const receipts = completed.all[stage].map((row) => structuredClone(row));
			change(receipts);
			assert.throws(() => roles.union(stage, receipts, 'success', context, 1), pattern);
		});
	refuse('missing role', (rows) => rows.pop(), /Missing or extra/);
	refuse('extra role', (rows) => rows.push(structuredClone(rows[0])), /Missing or extra/);
	refuse(
		'failed role',
		(rows) => {
			rows[0].result = 'failure';
		},
		/did not succeed/
	);
	refuse(
		'wrong OS',
		(rows) => {
			rows[0].host.os = 'win32';
		},
		/Wrong OS/
	);
	refuse(
		'wrong role',
		(rows) => {
			rows[0].cell.role = 'foreign-role';
		},
		/Unexpected stage role/
	);
	refuse(
		'wrong runtime bound',
		(rows) => {
			rows[0].cell.timeout_minutes++;
		},
		/Changed role/
	);
	refuse(
		'wrong source',
		(rows) => {
			rows[0].context.source_sha = 'b'.repeat(40);
		},
		/Foreign source/
	);
	refuse(
		'wrong run',
		(rows) => {
			rows[0].context.run_id = '4321';
		},
		/Foreign source/
	);
	refuse(
		'unknown field',
		(rows) => {
			rows[0].bypass = true;
		},
		/Closed stage/
	);
	refuse(
		'wrong stage',
		(rows) => {
			rows[0].stage = 'foreign';
		},
		/Foreign stage/
	);
	refuse(
		'future attempt',
		(rows) => {
			rows[0].attempt = 2;
		},
		/Future producer/
	);
	if (completed.all[stage].length > 1)
		refuse(
			'duplicate replaces a mandatory role',
			(rows) => {
				rows[1] = structuredClone(rows[0]);
			},
			/Duplicate/
		);
	if (stage !== 'unit') {
		refuse(
			'missing predecessor',
			(rows) => {
				rows[0].prior.pop();
			},
			/prior stage/
		);
		refuse(
			'failed predecessor',
			(rows) => {
				rows[0].prior[0].cells[0].result = 'failure';
			},
			/did not succeed/
		);
		refuse(
			'future predecessor',
			(rows) => {
				rows[0].prior.at(-1).cells[0].attempt = 2;
			},
			/future attempt/
		);
	}
}
check('wrong native architecture refuses', () => {
	// Each processor's cell that reports the other host.
	for (const stage of ['e2e', 'build']) {
		const rows = completed.all[stage].map((row) => structuredClone(row));
		rows.find((row) => row.cell.architecture.endsWith('amd64')).host.architecture = 'arm64';
		assert.throws(() => roles.union(stage, rows, 'success', context, 1), /Wrong architecture/);
	}
	const [apple] = roles.applePlan('e2e', context);
	assert.equal(apple.architecture, 'arm64');
	const prior = { context, chain: completed.all.e2e[0].prior };
	const onHost = (architecture) => () =>
		roles.record('e2e', apple, 'success', prior, context, { os: 'darwin', architecture }, 1);
	assert.doesNotThrow(onHost('arm64'));
	assert.throws(onHost('x64'), /Wrong architecture/);
});
check('successful earlier attempts survive a legitimate failed-jobs rerun', () => {
	const rows = completed.all.testbuild.map((row) => structuredClone(row));
	rows[1].attempt = 2;
	for (const stage of rows[1].prior) for (const cell of stage.cells) cell.attempt = 2;
	const proof = roles.union('testbuild', rows, 'success', context, 2);
	assert.equal(proof.chain[4].cells[0].attempt, 1);
	assert.equal(proof.chain[4].cells[1].attempt, 2);
	roles.legacyNeeds(proof, context);
});
check('newer receipt first retains a real oldest successful predecessor witness', () => {
	const rows = completed.all.testbuild.map((row) => structuredClone(row));
	rows[0].attempt = 2;
	for (const stage of rows[0].prior) for (const cell of stage.cells) cell.attempt = 2;
	const proof = roles.union('testbuild', rows, 'success', context, 2);
	assert.deepEqual(proof.chain.slice(0, -1), rows[1].prior);
	roles.legacyNeeds(proof, context);
});
check('backward lineage inside an otherwise current receipt refuses', () => {
	const rows = completed.all.testbuild.map((row) => structuredClone(row));
	rows[0].attempt = 3;
	rows[0].prior[0].cells[0].attempt = 2;
	assert.throws(
		() => roles.union('testbuild', rows, 'success', context, 3),
		/Backward predecessor attempt lineage/
	);
});
check('conflicting otherwise valid earlier host identity refuses', () => {
	const rows = completed.all.testbuild.map((row) => structuredClone(row));
	rows[1].prior[0].cells[0].host.architecture = 'x64';
	assert.throws(
		() => roles.union('testbuild', rows, 'success', context, 1),
		/Conflicting predecessor/
	);
});
check('direct predecessor identity is exact', () => {
	assert.equal(roles.aggregate({ launch: { result: 'success' } }, 'testbuild'), 'success');
	assert.throws(
		() =>
			roles.aggregate({ launch: { result: 'success' }, extra: { result: 'success' } }, 'testbuild'),
		/Closed stage/
	);
	assert.throws(
		() => roles.aggregate({ 'package-macos': { result: 'success' } }, 'testbuild'),
		/Closed stage/
	);
	// The test build's only direct predecessor is Build; E2E is reached through it.
	assert.equal(roles.aggregate(needsOf('testbuild'), ['build']), 'success');
	assert.deepEqual(Object.keys(needsOf('testbuild')), ['package-macos']);
	const partial = needsOf('testbuild');
	delete partial['package-macos'];
	assert.throws(() => roles.aggregate(partial, ['build']), /Closed stage/);
	const failed = { ...needsOf('testbuild'), 'package-macos': { result: 'failure' } };
	assert.throws(() => roles.aggregate(failed, ['build']), /Direct predecessor aggregate/);
	assert.throws(
		() => roles.aggregate({ ...needsOf('testbuild'), 'e2e-hs': { result: 'success' } }, ['build']),
		/Closed stage/
	);
});
check('artifact reader refuses duplicate fields and unexpected members', () => {
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-macos-stage-test-'));
	try {
		const file = path.join(directory, 'receipt.json');
		fs.writeFileSync(file, '{"schema":1,"schema":1}');
		assert.throws(() => roles.readReceipts(directory), /Duplicate/);
		fs.writeFileSync(file, JSON.stringify(completed.all.unit[0], null, 2) + '\n');
		assert.deepEqual(roles.readReceipts(directory), [completed.all.unit[0]]);
		fs.writeFileSync(file, JSON.stringify(completed.all.unit[0]));
		assert.throws(() => roles.readReceipts(directory), /not canonical/);
		fs.writeFileSync(file, ' '.repeat(65537));
		assert.throws(() => roles.readReceipts(directory), /size is invalid/);
		fs.writeFileSync(file, JSON.stringify(completed.all.unit[0], null, 2) + '\n');
		fs.writeFileSync(path.join(directory, 'unexpected.json'), '{}');
		assert.throws(() => roles.readReceipts(directory), /Foreign stage/);
	} finally {
		fs.rmSync(directory, { recursive: true });
	}
});
check('existing scope owner admits every retained Mac command after address relocation', () => {
	const source = fs.readFileSync(
		path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'),
		'utf8'
	);
	const scoped = require('./fixtures/ci-scoped-full-branches.cjs');
	const projected = scoped.projectScopedSteps(
		source,
		`${repoPaths.rel('github.workflows')}/ci-macos.yml`
	);
	assert.ok(projected.length > 0 && projected !== source);
});

// One more than the single-cell Unit: a duplicate Unit row now replaces a mandatory group;
// one more for the Intel managed native split; eighteen for the Integration stage's own
// aggregate and receipt refusals.
assert.equal(
	controls,
	105,
	'all original stage and receipt controls and the managed Ollama build job control remain present'
);
check('Unit lots are the module groups, each one complete stubbed cell', () => {
	const groups = roles.unitGroups();
	// Deliberately narrow: these are the macOS shard GROUP names, not source trees
	// (platform/ tests belong to the core group), so the source-tree scan gate does not apply.
	const shardGroupNames = 'meta core modules menu_llm menu_input ui other'.split(' ');
	assert.deepEqual(groups, shardGroupNames);
	assert.deepEqual(roles.displayPlan('unit', context), {
		matrix: { lot: groups },
		metadata: Object.fromEntries(
			groups.map((group) => [
				group,
				{
					role: 'lua-unit-meta',
					runner: 'ubuntu-latest',
					architecture: 'stubbed',
					timeout_minutes: 360,
					scenario: group
				}
			])
		)
	});
	for (const [index, group] of groups.entries())
		assert.deepEqual(roles.selectUnitLot(group, context), roles.plan('unit', context)[index]);
	for (const name of [
		undefined,
		'',
		'lua-unit-meta',
		'Lua unit and meta (stubbed)',
		'META',
		'foreign'
	])
		assert.throws(() => roles.selectUnitLot(name, context), /Missing or foreign human lot/);
});
check('E2E human lots retain native architectures and scoped manual roles', () => {
	const intel = [
		'Virtual-keyboard replay (stubbed)',
		'Managed Ollama build (macOS 15, Intel)',
		'Native XCTest (macOS 15, Intel)',
		'Managed Ollama (macOS 15, Intel)'
	];
	const launcher = 'Launcher XCTest and native probes (macOS 26)';
	const ollama = [
		'Managed Ollama build (macOS 15, Apple silicon)',
		'Managed Ollama (macOS 15, Apple silicon)'
	];
	const canvas = 'Tooltip canvas (macOS 15, Apple silicon)';
	const lots = (change) => roles.displayPlan('e2e', { ...context, ...change }).matrix.lot;
	const manual = { event_name: 'workflow_dispatch' };
	assert.deepEqual(lots({}), [...intel, ...ollama, launcher, canvas]);
	assert.deepEqual(lots(manual), [
		...intel,
		'Lease silence (macOS 15, Intel)',
		...ollama,
		launcher,
		canvas,
		'Archive update controls (macOS 26)',
		'Lease silence (macOS 15, Apple silicon)'
	]);
	assert.deepEqual(lots({ ...manual, release: true }), [...intel, ...ollama, launcher, canvas]);
});
check('installed-app lots expose every exact scenario and release architecture', () => {
	for (const release of [false, true])
		assert.deepEqual(roles.displayPlan('testbuild', { ...context, release }).matrix, {
			lot: [
				'Installed app: clean, karabiner config (macOS 15, Intel)',
				'Installed app: upgraded (macOS 15, Intel)',
				'Installed app: clean, karabiner config (macOS 15, Apple silicon)',
				'Installed app: upgraded, cold MLX bootstrap (macOS 26)',
				'Cold native bootstrap (macOS 15, Apple silicon)'
			]
		});
});
for (const [name, ctx] of [
	['push', context],
	['manual', { ...context, event_name: 'workflow_dispatch' }],
	['release', { ...context, event_name: 'workflow_dispatch', release: true }]
]) {
	for (const stage of ['unit', 'e2e', 'testbuild']) {
		check(name + ' ' + stage + ' maps each lot back to the complete old cell exactly once', () => {
			const displayed = roles.displayPlan(stage, ctx);
			const original = [...roles.plan(stage, ctx), ...roles.applePlan(stage, ctx)];
			assert.deepEqual(Object.keys(displayed), ['matrix', 'metadata']);
			assert.deepEqual(Object.keys(displayed.matrix), ['lot']);
			assert.equal(displayed.matrix.lot.length, original.length);
			assert.equal(new Set(displayed.matrix.lot).size, original.length);
			assert.deepEqual(Object.keys(displayed.metadata), displayed.matrix.lot);
			assert.deepEqual(Object.values(displayed.metadata), original);
			assert.deepEqual(
				displayed.matrix.lot.map((lot) => roles.selectLot(stage, lot, displayed.metadata, ctx)),
				original
			);
			for (const lot of displayed.matrix.lot)
				assert.doesNotMatch(lot, /e2e-hs|macos-|ubuntu-|timeout_minutes|\b360\b/);
		});
	}
}
check(
	'human-lot renderer refuses foreign roles, stages, native architectures and scenarios',
	() => {
		const selected = roles
			.applePlan('e2e', context)
			.find((cell) => cell.role === 'managed-ollama-native');
		assert.throws(() => roles.humanLot('unit', selected), /Unknown human lot stage or role/);
		assert.throws(
			() => roles.humanLot('e2e', { ...selected, architecture: 'host' }),
			/Unknown human lot architecture/
		);
		assert.throws(
			() => roles.humanLot('e2e', { ...selected, scenario: 'clean' }),
			/Unexpected scenario/
		);
		assert.throws(
			() => roles.humanLot('testbuild', { ...roles.plan('testbuild', context)[0], scenario: '' }),
			/Invalid launch lot/
		);
		for (const scenario of ['clean__', 'clean___upgraded', 'clean__clean', 'Clean'])
			assert.throws(
				() => roles.humanLot('testbuild', { ...roles.plan('testbuild', context)[0], scenario }),
				/launch lot/
			);
		assert.throws(() => roles.displayPlan('build', context), /no human lot matrix/);
	}
);
const lotContext = { ...context, event_name: 'workflow_dispatch', release: true };
const lotStage = 'testbuild';
const lotPlan = roles.displayPlan(lotStage, lotContext);
const selectedLot = 'Installed app: clean, karabiner config (macOS 15, Apple silicon)';
for (const [name, mutate] of [
	['missing selected lot', (map) => delete map[selectedLot]],
	[
		'missing unselected lot',
		(map) => delete map['Installed app: clean, karabiner config (macOS 15, Intel)']
	],
	['foreign lot alias', (map) => (map.foreign = structuredClone(map[selectedLot]))],
	[
		'duplicate cell under another authored lot',
		(map) =>
			(map['Installed app: clean, karabiner config (macOS 15, Intel)'] = structuredClone(
				map[selectedLot]
			))
	],
	['wrong role', (map) => (map[selectedLot].role = 'cold-bootstrap-native')],
	['wrong runner', (map) => (map[selectedLot].runner = 'macos-latest')],
	['wrong architecture', (map) => (map[selectedLot].architecture = 'amd64')],
	['wrong runtime bound', (map) => map[selectedLot].timeout_minutes++],
	['wrong scenario', (map) => (map[selectedLot].scenario = 'upgraded')],
	['foreign cell field', (map) => (map[selectedLot].bypass = true)],
	['missing cell field', (map) => delete map[selectedLot].scenario]
]) {
	check('whole lot metadata refuses ' + name, () => {
		const metadata = structuredClone(lotPlan.metadata);
		mutate(metadata);
		assert.throws(
			() => roles.selectLot(lotStage, selectedLot, metadata, lotContext),
			/Complete human lot metadata map differs/
		);
	});
}
check('whole lot metadata refuses a foreign profile and duplicate wire keys', () => {
	assert.throws(
		// The two profiles hold the same cells; their scenarios tell them apart.
		() =>
			roles.selectLot(lotStage, selectedLot, lotPlan.metadata, {
				...context,
				scenarios: ['clean', 'upgraded']
			}),
		/Complete human lot metadata map differs/
	);
	const { parseClosedJson } = require('../ci/release/dev-release-qualification.cjs');
	const entry = JSON.stringify(selectedLot) + ':' + JSON.stringify(lotPlan.metadata[selectedLot]);
	assert.throws(
		() =>
			roles.selectLot(
				lotStage,
				selectedLot,
				parseClosedJson('{' + entry + ',' + entry + '}'),
				lotContext
			),
		/Duplicate/
	);
});
check('metadata key order has no meaning while the complete cell values remain exact', () => {
	const reordered = Object.fromEntries(
		Object.entries(lotPlan.metadata)
			.reverse()
			.map(([lot, selected]) => [lot, Object.fromEntries(Object.entries(selected).reverse())])
	);
	assert.deepEqual(
		roles.selectLot(lotStage, selectedLot, reordered, lotContext),
		lotPlan.metadata[selectedLot]
	);
});
for (const lot of [
	undefined,
	null,
	'',
	'launch',
	'Installed app: clean',
	'Installed app: clean (ARM64)'
])
	check('closed lot selection refuses ' + JSON.stringify(lot), () => {
		assert.throws(
			() => roles.selectLot(lotStage, lot, lotPlan.metadata, lotContext),
			/Missing or foreign human lot/
		);
	});
for (const receiver of ['e2e', 'testbuild']) {
	check(receiver + ' validates the whole lot map before any predecessor access', () => {
		const displayed = roles.displayPlan(receiver, context);
		const metadata = structuredClone(displayed.metadata);
		delete metadata[displayed.matrix.lot.at(-1)];
		const needs = new Proxy(
			{},
			{
				ownKeys() {
					throw new Error('NEEDS_ACCESSED');
				}
			}
		);
		let reads = 0;
		assert.throws(
			() =>
				roles.admit(receiver, displayed.matrix.lot[0], metadata, needs, context, 1, () => {
					reads++;
					return roles.PREDECESSORS[receiver].flatMap((stage) => completed.all[stage]);
				}),
			/Complete human lot metadata map differs/
		);
		assert.equal(reads, 0);
	});
}
for (const receiver of ['integration', 'e2e', 'build', 'testbuild']) {
	const displayed = ['integration', 'build'].includes(receiver)
		? undefined
		: roles.displayPlan(receiver, context);
	const lot = displayed?.matrix.lot[0];
	const receipts = () => roles.PREDECESSORS[receiver].flatMap((stage) => completed.all[stage]);
	check(receiver + ' admission retains aggregate custody and the exact prior proof', () => {
		let reads = 0;
		const proof = roles.admit(
			receiver,
			lot,
			displayed?.metadata,
			needsOf(receiver),
			context,
			1,
			() => {
				reads++;
				return receipts();
			}
		);
		assert.deepEqual(proof, { context, chain: completed.all[receiver][0].prior });
		assert.deepEqual(
			proof.chain.map((row) => row.stage),
			roles.priorStages(receiver)
		);
		assert.equal(reads, 1);
	});
	for (const result of ['failure', 'cancelled', 'skipped'])
		check(
			receiver + ' lot admission preserves ' + result + ' aggregate refusal before read',
			() => {
				for (const stage of roles.PREDECESSORS[receiver]) {
					let reads = 0;
					const needs = {
						...needsOf(receiver),
						...Object.fromEntries(roles.STAGE_JOBS[stage].map((job) => [job, { result }]))
					};
					assert.throws(
						() =>
							roles.admit(receiver, lot, displayed?.metadata, needs, context, 1, () => {
								reads++;
								return receipts();
							}),
						/Direct predecessor aggregate/
					);
					assert.equal(reads, 0);
				}
			}
		);
}
for (const stage of roles.STAGES) {
	check(stage + ' lot recording preserves every original receipt field and complete cell', () => {
		const displayed = ['integration', 'build'].includes(stage)
			? undefined
			: roles.displayPlan(stage, context);
		for (const [index, selected] of roles.plan(stage, context).entries()) {
			const original = completed.all[stage][index];
			assert.deepEqual(
				roles.recordLot(
					stage,
					selected,
					'success',
					{ context, chain: original.prior },
					context,
					host(selected),
					1,
					displayed?.matrix.lot[index],
					displayed?.metadata
				),
				original
			);
		}
	});
	if (!['integration', 'build'].includes(stage))
		check(stage + ' lot recording refuses a missing or foreign displayed lot', () => {
			const selected = roles.plan(stage, context)[0];
			const prior = { context, chain: completed.all[stage][0].prior };
			const displayed = roles.displayPlan(stage, context);
			for (const lot of [undefined, 'foreign'])
				assert.throws(
					() =>
						roles.recordLot(
							stage,
							selected,
							'success',
							prior,
							context,
							host(selected),
							1,
							lot,
							displayed.metadata
						),
					/Missing or foreign human lot/
				);
		});
}
check('recording refuses another valid cell under the selected human lot', () => {
	const selected = roles.plan('e2e', context)[3];
	const prior = { context, chain: completed.all.e2e[3].prior };
	const displayed = roles.displayPlan('e2e', context);
	assert.throws(
		() =>
			roles.recordLot(
				'e2e',
				selected,
				'success',
				prior,
				context,
				host(selected),
				1,
				'Managed Ollama (macOS 15, Apple silicon)',
				displayed.metadata
			),
		/Selected human lot and receipt cell differ/
	);
});
assert.equal(controls, 164, 'original controls and human lot transport controls all execute');
check('role labels retain the independent authored human names without runtime metadata', () => {
	for (const [stage, role, architecture, scenario, expected] of [
		['unit', 'lua-unit-meta', 'stubbed', 'meta', 'meta'],
		['unit', 'lua-unit-meta', 'stubbed', 'other', 'other'],
		['e2e', 'e2e-hs', 'stubbed', '', 'Virtual-keyboard replay (stubbed)'],
		['e2e', 'tooltip-canvas', 'arm64', '', 'Tooltip canvas (macOS 15, Apple silicon)'],
		['e2e', 'managed-ollama-native', 'arm64', '', 'Managed Ollama (macOS 15, Apple silicon)'],
		['e2e', 'managed-ollama-native', 'amd64', '', 'Managed Ollama (macOS 15, Intel)'],
		['e2e', 'managed-ollama-build', 'arm64', '', 'Managed Ollama build (macOS 15, Apple silicon)'],
		['e2e', 'managed-ollama-build', 'amd64', '', 'Managed Ollama build (macOS 15, Intel)'],
		['e2e', 'item36-native', 'host', '', 'Archive update controls (macOS 26)'],
		['e2e', 'launcher-native', 'host', '', 'Launcher XCTest and native probes (macOS 26)'],
		['e2e', 'lease-silence-native', 'arm64', '', 'Lease silence (macOS 15, Apple silicon)'],
		['e2e', 'lease-silence-native', 'amd64', '', 'Lease silence (macOS 15, Intel)'],
		[
			'testbuild',
			'launch',
			'arm64',
			'karabiner_config',
			'Installed app: karabiner config (macOS 15, Apple silicon)'
		],
		['testbuild', 'launch', 'amd64', 'upgraded', 'Installed app: upgraded (macOS 15, Intel)'],
		[
			'testbuild',
			'launch',
			'amd64',
			'clean__karabiner_config',
			'Installed app: clean, karabiner config (macOS 15, Intel)'
		],
		[
			'testbuild',
			'cold-bootstrap-native',
			'arm64',
			'',
			'Cold native bootstrap (macOS 15, Apple silicon)'
		]
	])
		assert.equal(roles.roleLot(stage, role, architecture, scenario), expected);
});
check(
	'role labels refuse invalid argument types and foreign stage role architecture or scenario',
	() => {
		const args = ['e2e', 'managed-ollama-native', 'arm64', ''];
		for (let index = 0; index < args.length; index++) {
			for (const value of [undefined, null, 1, [], {}]) {
				const changed = args.slice();
				changed[index] = value;
				assert.throws(() => roles.roleLot(...changed), /Invalid human lot/);
			}
		}
		for (const changed of [
			['unit', 'managed-ollama-native', 'arm64', ''],
			['unit', 'lua-unit-meta', 'stubbed', ''],
			['unit', 'lua-unit-meta', 'stubbed', 'foreign'],
			['unit', 'lua-unit-meta', 'arm64', 'meta'],
			['e2e', 'foreign', 'arm64', ''],
			['e2e', 'managed-ollama-native', 'host', ''],
			['e2e', 'launcher-native', 'arm64', ''],
			['e2e', 'launcher-native', 'host', 'xctest'],
			['e2e', 'managed-ollama-native', 'arm64', 'clean'],
			['testbuild', 'launch', 'arm64', ''],
			['testbuild', 'launch', 'arm64', 'clean forged']
		])
			assert.throws(() => roles.roleLot(...changed));
	}
);
check('full-cell human labels still reject incomplete cells and foreign fields', () => {
	assert.throws(
		() =>
			roles.humanLot('e2e', {
				role: 'managed-ollama-native',
				architecture: 'arm64',
				scenario: ''
			}),
		/Closed stage receipt fields required/
	);
	assert.throws(
		() => roles.humanLot('e2e', { ...roles.plan('e2e', context)[2], lot: 'forged' }),
		/Closed stage receipt fields required/
	);
});
assert.equal(controls, 167, 'all original, human lot transport and role-label controls execute');
/** Admit the Unit group matrix while preserving its complete receipt-producing source chain. */
function assertLiteralUnit(source) {
	const job = YAML.parse(source, { uniqueKeys: true }).jobs['test-hs'];
	assert.ok(job && Array.isArray(job.steps), 'Missing actual Unit job');
	assert.deepEqual(
		Object.fromEntries(Object.entries(job).filter(([key]) => key !== 'steps')),
		{
			name: 'Unit tests',
			'runs-on': 'ubuntu-latest',
			'timeout-minutes': 360,
			strategy: { 'fail-fast': false, matrix: { lot: roles.unitGroups() } },
			env: { MACOS_STAGE_LOT: '${{ matrix.lot }}' }
		},
		"Unit must be one matrix row per module group, in the groups' order"
	);
	// The Integration cell plans E2E; no unit cell does.
	assert.ok(
		!job.steps.some((step) => step.id === 'stage-plan'),
		'Only the Integration cell plans the E2E cells'
	);
	function exact(name, expected) {
		const matches = job.steps.filter((step) => step.name === name);
		assert.equal(matches.length, 1, 'Missing or duplicate Unit custody step');
		assert.deepEqual(matches[0], { name, ...expected }, 'Unit receipt custody source differs');
	}
	exact('Admit the authored unit lot', {
		id: 'stage-selection',
		run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs select unit`
	});
	exact('Record actual stage role outcome', {
		if: 'always()',
		env: {
			MACOS_STAGE_CELL: '${{ steps.stage-selection.outputs.cell }}',
			MACOS_STAGE_RESULT: '${{ job.status }}'
		},
		run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs record unit - "$RUNNER_TEMP/macos-stage-output/receipt.json"`
	});
	exact('Retain exact stage role outcome', {
		if: 'always()',
		uses: 'actions/upload-artifact@v4',
		with: {
			name: "macos-stage-unit-${{ fromJSON(steps.stage-selection.outputs.cell).role }}-${{ fromJSON(steps.stage-selection.outputs.cell).runner }}-${{ fromJSON(steps.stage-selection.outputs.cell).scenario || 'default' }}-${{ github.run_id }}",
			path: '${{ runner.temp }}/macos-stage-output/receipt.json',
			'if-no-files-found': 'error',
			'retention-days': 7,
			overwrite: true
		}
	});
	// Each row runs only its admitted cell's group, never the whole suite.
	const tests = job.steps.filter((step) => step.name === 'Run unit + meta tests');
	assert.equal(tests.length, 1, 'Missing or duplicate Unit test step');
	assert.equal(
		tests[0].env?.MACOS_UNIT_GROUP,
		'${{ fromJSON(steps.stage-selection.outputs.cell).scenario }}',
		'The test group must come from the admitted cell'
	);
	assert.equal(
		tests[0].run.split('lua5.4 tests/run.lua --module="$MACOS_UNIT_GROUP"\n').length,
		2,
		'The Unit row must run exactly its module group'
	);
	assert.equal(tests[0].run.split('tests/run.lua').length, 2, 'One Unit runner command');
	// The whole-tree lint runs once, on the catch-all lot, so renaming that
	// group cannot silently drop it and no other lot pays for it again.
	const catchAll = roles.unitGroups().at(-1);
	for (const name of ['Install luacheck', 'Run luacheck (non-blocking)']) {
		const lint = job.steps.filter((step) => step.name === name);
		assert.equal(lint.length, 1, 'Missing or duplicate Unit lint step');
		assert.equal(
			lint[0].if,
			`matrix.lot == '${catchAll}'`,
			'The Unit lint must run once, on the catch-all lot'
		);
	}
	assert.equal(
		job.steps.filter((step) => /luacheck/.test(step.run ?? '')).length,
		2,
		'Only the catch-all lint steps may install or run luacheck'
	);
	const selectAt = job.steps.findIndex((step) => step.id === 'stage-selection');
	const testAt = job.steps.findIndex((step) => step.name === 'Run unit + meta tests');
	const recordAt = job.steps.findIndex((step) => step.name === 'Record actual stage role outcome');
	assert.ok(
		selectAt >= 0 && selectAt < testAt && testAt < recordAt,
		'Unit selection and real tests must precede its receipt'
	);
	return job;
}

/** Admit the one Integration cell: its group, its predecessor receipts and its E2E plan. */
function assertLiteralIntegration(source) {
	const job = YAML.parse(source, { uniqueKeys: true }).jobs['integration-hs'];
	assert.ok(job && Array.isArray(job.steps), 'Missing actual Integration job');
	const [cell] = roles.plan('integration', context);
	assert.deepEqual(
		Object.fromEntries(Object.entries(job).filter(([key]) => key !== 'steps')),
		{
			name: 'Integration tests (Lua module wiring, stubbed hs)',
			// The change impact plan runs the stages after Unit.
			if: 'inputs.tail',
			'runs-on': cell.runner,
			'timeout-minutes': cell.timeout_minutes,
			needs: ['test-hs'],
			outputs: {
				e2e_matrix: '${{ steps.stage-plan.outputs.e2e_matrix }}',
				e2e_ollama_build_matrix: '${{ steps.stage-plan.outputs.e2e_ollama_build_matrix }}',
				apple_ollama_build_matrix: '${{ steps.stage-plan.outputs.apple_ollama_build_matrix }}',
				apple_e2e_matrix: '${{ steps.stage-plan.outputs.apple_e2e_matrix }}',
				e2e_metadata: '${{ steps.stage-plan.outputs.e2e_metadata }}'
			}
		},
		'Integration must be one stubbed cell after every Unit cell'
	);
	function exact(name, expected) {
		const matches = job.steps.filter((step) => step.name === name);
		assert.equal(matches.length, 1, 'Missing or duplicate Integration custody step');
		assert.deepEqual(matches[0], { name, ...expected }, 'Integration custody source differs');
	}
	exact('Download exact prior stage receipts', {
		uses: 'actions/download-artifact@v4',
		with: {
			pattern: 'macos-stage-unit-*-${{ github.run_id }}',
			path: '${{ runner.temp }}/macos-stage-inputs'
		}
	});
	exact('Admit complete successful predecessor stage', {
		id: 'stage-admission',
		env: { MACOS_STAGE_NEEDS: '${{ toJSON(needs) }}' },
		run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs admit integration "$RUNNER_TEMP/macos-stage-inputs" "$RUNNER_TEMP/macos-stage-prior.json"`
	});
	exact('Run integration tests', {
		'working-directory': `${repoPaths.rel('ergoptia.macos')}`,
		env: { LUA: 'lua5.4' },
		run:
			'node ../../../../tools/test/report.cjs --name macos-lua --json "${{ runner.temp }}/macos-lua.json" -- lua5.4 tests/run.lua --module=' +
			cell.scenario
	});
	exact('Resolve exact E2E stage roles', {
		id: 'stage-plan',
		run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs plan e2e`
	});
	exact('Record actual stage role outcome', {
		if: 'always()',
		env: { MACOS_STAGE_CELL: JSON.stringify(cell), MACOS_STAGE_RESULT: '${{ job.status }}' },
		run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs record integration "$RUNNER_TEMP/macos-stage-prior.json" "$RUNNER_TEMP/macos-stage-output/receipt.json"`
	});
	exact('Retain exact stage role outcome', {
		if: 'always()',
		uses: 'actions/upload-artifact@v4',
		with: {
			name: `macos-stage-integration-${cell.role}-${cell.runner}-${cell.scenario}-\${{ github.run_id }}`,
			path: '${{ runner.temp }}/macos-stage-output/receipt.json',
			'if-no-files-found': 'error',
			'retention-days': 7,
			overwrite: true
		}
	});
	const at = (name) => job.steps.findIndex((step) => step.name === name);
	assert.ok(
		at('Admit complete successful predecessor stage') < at('Run integration tests') &&
			at('Run integration tests') < at('Resolve exact E2E stage roles') &&
			at('Resolve exact E2E stage roles') < at('Record actual stage role outcome'),
		'Admission and real tests precede the E2E plan and the receipt'
	);
	return job;
}

const literalUnitSource = fs.readFileSync(
	path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'),
	'utf8'
);
check('actual Unit source is the group matrix and retains its exact custody', () => {
	assertLiteralUnit(literalUnitSource);
});
for (const [name, mutate] of [
	[
		'old singleton matrix',
		(job) => {
			job.strategy = { 'fail-fast': false, matrix: { lot: ['Lua unit and meta (stubbed)'] } };
		}
	],
	[
		'empty matrix strategy',
		(job) => {
			job.strategy = {};
		}
	],
	[
		'a literal lot instead of the matrix lot',
		(job) => {
			job.env.MACOS_STAGE_LOT = 'meta';
		}
	],
	[
		'a module group missing from the matrix',
		(job) => {
			job.strategy.matrix.lot = job.strategy.matrix.lot.filter((group) => group !== 'other');
		}
	],
	[
		'a foreign group in the matrix',
		(job) => {
			job.strategy.matrix.lot.push('foreign');
		}
	],
	[
		'reordered module groups',
		(job) => {
			job.strategy.matrix.lot.reverse();
		}
	],
	[
		'fail-fast rows',
		(job) => {
			job.strategy['fail-fast'] = true;
		}
	],
	[
		'every row running the whole suite',
		(job) => {
			const step = job.steps.find((entry) => entry.name === 'Run unit + meta tests');
			step.run = step.run.replace(' --module="$MACOS_UNIT_GROUP"', '');
		}
	],
	[
		'a group taken from the matrix instead of the admitted cell',
		(job) => {
			job.steps.find((entry) => entry.name === 'Run unit + meta tests').env.MACOS_UNIT_GROUP =
				'${{ matrix.lot }}';
		}
	],
	[
		'missing lot',
		(job) => {
			delete job.env.MACOS_STAGE_LOT;
		}
	],
	[
		'foreign lot',
		(job) => {
			job.env.MACOS_STAGE_LOT = 'Lua unit and meta (native)';
		}
	],
	[
		'wrong runner',
		(job) => {
			job['runs-on'] = 'macos-latest';
		}
	],
	[
		'changed timeout',
		(job) => {
			job['timeout-minutes']++;
		}
	],
	[
		'matrix-style API title',
		(job) => {
			job.name += ' (Lua unit and meta (stubbed))';
		}
	],
	[
		'missing selection',
		(job) => {
			job.steps = job.steps.filter((step) => step.id !== 'stage-selection');
		}
	],
	[
		'duplicate selection',
		(job) => {
			job.steps.push(structuredClone(job.steps.find((step) => step.id === 'stage-selection')));
		}
	],
	[
		'forgiven selection',
		(job) => {
			job.steps.find((step) => step.id === 'stage-selection')['continue-on-error'] = true;
		}
	],
	[
		'foreign selection command',
		(job) => {
			job.steps.find((step) => step.id === 'stage-selection').run += ' || true';
		}
	],
	[
		'an E2E plan back in a unit cell',
		(job) => {
			job.steps.push({
				name: 'Resolve exact E2E stage roles',
				id: 'stage-plan',
				run: `node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs plan e2e`
			});
		}
	],
	[
		'foreign receipt cell',
		(job) => {
			job.steps.find(
				(step) => step.name === 'Record actual stage role outcome'
			).env.MACOS_STAGE_CELL = '${{ toJSON(matrix) }}';
		}
	],
	[
		'wrong receipt stage',
		(job) => {
			job.steps.find((step) => step.name === 'Record actual stage role outcome').run =
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs record e2e - receipt.json`;
		}
	],
	[
		'missing receipt file forgiven',
		(job) => {
			job.steps.find((step) => step.name === 'Retain exact stage role outcome').with[
				'if-no-files-found'
			] = 'warn';
		}
	],
	[
		'receipt before tests',
		(job) => {
			const at = job.steps.findIndex((step) => step.name === 'Record actual stage role outcome');
			job.steps.unshift(job.steps.splice(at, 1)[0]);
		}
	]
])
	check('literal Unit source refuses ' + name, () => {
		const changed = YAML.parse(literalUnitSource, { uniqueKeys: true });
		mutate(changed.jobs['test-hs']);
		assert.throws(() => assertLiteralUnit(YAML.stringify(changed)));
	});
check('literal Unit lot produces the unchanged complete role and receipt', () => {
	const job = assertLiteralUnit(literalUnitSource),
		lot = job.strategy.matrix.lot[0];
	assert.equal(job.env.MACOS_STAGE_LOT, '${{ matrix.lot }}');
	const selected = roles.selectUnitLot(lot, context);
	assert.deepEqual(selected, roles.plan('unit', context)[0]);
	const receipt = roles.recordLot(
		'unit',
		selected,
		'success',
		{ context, chain: [] },
		context,
		{ os: 'linux', architecture: 'x64' },
		1,
		lot,
		undefined
	);
	assert.deepEqual(
		receipt,
		roles.record(
			'unit',
			selected,
			'success',
			{ context, chain: [] },
			context,
			{ os: 'linux', architecture: 'x64' },
			1
		)
	);
	// The stage admits only a receipt from every module group.
	assert.throws(() => roles.union('unit', [receipt], 'success', context, 1), /Missing or extra/);
	const receipts = roles
		.plan('unit', context)
		.map((cell) =>
			roles.recordLot(
				'unit',
				cell,
				'success',
				{ context, chain: [] },
				context,
				{ os: 'linux', architecture: 'x64' },
				1,
				cell.scenario,
				undefined
			)
		);
	const proof = roles.union('unit', receipts, 'success', context, 1);
	assert.deepEqual(proof.chain[0].cells[0].cell, selected);
	assert.deepEqual(
		proof.chain[0].cells.map((row) => row.cell.scenario),
		roles.unitGroups()
	);
	for (const cell of [
		{ ...selected, role: 'e2e-hs' },
		{ ...selected, architecture: 'arm64' },
		{ ...selected, timeout_minutes: 359 }
	])
		assert.throws(() =>
			roles.recordLot(
				'unit',
				cell,
				'success',
				{ context, chain: [] },
				context,
				{ os: 'linux', architecture: 'x64' },
				1,
				lot,
				undefined
			)
		);
});
check('actual Integration source is one admitted stubbed cell with its E2E plan', () => {
	assertLiteralIntegration(literalUnitSource);
});
for (const [name, mutate] of [
	[
		'a missing Unit predecessor',
		(job) => {
			delete job.needs;
		}
	],
	[
		'a foreign E2E plan',
		(job) => {
			job.steps.find((step) => step.id === 'stage-plan').run =
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs plan testbuild`;
		}
	],
	[
		'the whole suite instead of the integration group',
		(job) => {
			const step = job.steps.find((entry) => entry.name === 'Run integration tests');
			step.run = step.run.replace(' --module=integration', '');
		}
	],
	[
		'a foreign receipt cell',
		(job) => {
			job.steps.find(
				(step) => step.name === 'Record actual stage role outcome'
			).env.MACOS_STAGE_CELL = '${{ toJSON(matrix) }}';
		}
	],
	[
		'a receipt of another stage',
		(job) => {
			job.steps.find((step) => step.name === 'Record actual stage role outcome').run =
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs record unit - receipt.json`;
		}
	],
	[
		'admission of another stage',
		(job) => {
			job.steps.find((step) => step.id === 'stage-admission').run =
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs admit e2e "$RUNNER_TEMP/macos-stage-inputs" "$RUNNER_TEMP/macos-stage-prior.json"`;
		}
	],
	[
		'receipts of another stage',
		(job) => {
			job.steps.find((step) => step.name === 'Download exact prior stage receipts').with.pattern =
				'macos-stage-e2e-*-${{ github.run_id }}';
		}
	],
	[
		'a plan before the tests',
		(job) => {
			const at = job.steps.findIndex((step) => step.id === 'stage-plan');
			job.steps.unshift(job.steps.splice(at, 1)[0]);
		}
	]
])
	check('literal Integration source refuses ' + name, () => {
		const changed = YAML.parse(literalUnitSource, { uniqueKeys: true });
		mutate(changed.jobs['integration-hs']);
		assert.throws(() => assertLiteralIntegration(YAML.stringify(changed)));
	});
assert.equal(
	controls,
	201,
	'all prior 167 controls, 25 Unit matrix controls and 9 Integration cell controls execute'
);

/** The native composition validator needs the approved commit's complete HEAD ancestry. */
function assertManagedNativeHistory(workflow) {
	const condition =
		"${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'managed-ollama-native' }}";
	const checkouts = workflow.jobs['e2e-hs'].steps.filter(
		(step) => step.uses === 'actions/checkout@v4' && step.if === condition
	);
	assert.equal(checkouts.length, 1, 'Exact managed native checkout required');
	assert.deepEqual(
		checkouts[0].with,
		{ 'fetch-depth': 0, filter: 'blob:none' },
		'Managed native ancestry requires complete Git history, without old file contents'
	);
	return checkouts[0];
}
check('managed native checkout retains full history for approved source ancestry', () => {
	assertManagedNativeHistory(YAML.parse(literalUnitSource, { uniqueKeys: true }));
});
for (const [name, mutate] of [
	['missing history input', (checkout) => delete checkout.with],
	['depth one', (checkout) => (checkout.with['fetch-depth'] = 1)],
	['boolean depth', (checkout) => (checkout.with['fetch-depth'] = false)],
	['other finite depth', (checkout) => (checkout.with['fetch-depth'] = 2)],
	['every old file content', (checkout) => delete checkout.with.filter],
	['a history without its trees', (checkout) => (checkout.with.filter = 'tree:0')],
	[
		'full history on the wrong role',
		(checkout, workflow) => {
			delete checkout.with;
			const other = workflow.jobs['e2e-hs'].steps.find(
				(step) => step.uses === 'actions/checkout@v4' && step.if !== checkout.if
			);
			assert.ok(other, 'A distinct checkout must witness wrong-role refusal');
			other.with = { 'fetch-depth': 0, filter: 'blob:none' };
		}
	],
	[
		'changed role guard',
		(checkout) => {
			checkout.if = checkout.if.replace("'managed-ollama-native'", "'tooltip-canvas'");
		}
	]
])
	check('managed native history refuses ' + name, () => {
		const changed = YAML.parse(literalUnitSource, { uniqueKeys: true });
		mutate(assertManagedNativeHistory(changed), changed);
		assert.throws(() => assertManagedNativeHistory(changed), assert.AssertionError);
	});
assert.equal(
	controls,
	210,
	'all prior 201 controls and nine managed native history controls execute'
);

// The stage graph is a chain: Build admits E2E and the test build admits Build.
const testbuildLot = roles.displayPlan('testbuild', context);
const admitTestbuild = (receipts, needs = needsOf('testbuild'), ctx = context, attempt = 1) =>
	roles.admit(
		'testbuild',
		testbuildLot.matrix.lot[0],
		testbuildLot.metadata,
		needs,
		ctx,
		attempt,
		() => receipts
	);
check('stage graph is one chain that keeps every earlier stage once, in order', () => {
	assert.deepEqual(roles.PREDECESSORS, {
		unit: [],
		integration: ['unit'],
		e2e: ['integration'],
		build: ['e2e'],
		testbuild: ['build']
	});
	assert.deepEqual(
		roles.STAGES.map((stage) => roles.priorStages(stage)),
		[
			[],
			['unit'],
			['unit', 'integration'],
			['unit', 'integration', 'e2e'],
			['unit', 'integration', 'e2e', 'build']
		]
	);
	assert.deepEqual(
		completed.proof.chain.map((row) => row.stage),
		roles.STAGES
	);
	assert.deepEqual(
		completed.all.integration[0].prior.map((row) => row.stage),
		['unit']
	);
	assert.deepEqual(
		completed.all.e2e[0].prior.map((row) => row.stage),
		['unit', 'integration']
	);
	assert.deepEqual(
		completed.all.build[0].prior.map((row) => row.stage),
		['unit', 'integration', 'e2e']
	);
	assert.throws(
		() => roles.admit('unit', undefined, undefined, {}, context, 1, () => []),
		/Unknown receiving stage/
	);
});
check(
	'no stage admits two direct predecessors: every stage waits for exactly the one before',
	() => {
		for (const [index, stage] of roles.STAGES.entries())
			assert.deepEqual(roles.PREDECESSORS[stage], index === 0 ? [] : [roles.STAGES[index - 1]]);
	}
);
for (const [name, receipts, pattern] of [
	['missing Build', () => [], /Missing or extra/],
	['an E2E receipt instead of Build', () => completed.all.e2e, /Foreign stage receipt/],
	[
		'an E2E receipt beside Build',
		() => [...completed.all.e2e, ...completed.all.build],
		/Foreign stage receipt/
	],
	[
		'a Unit receipt',
		() => [...completed.all.build, completed.all.unit[0]],
		/Foreign stage receipt/
	],
	[
		'a test-build receipt',
		() => [...completed.all.build, completed.all.testbuild[0]],
		/Foreign stage receipt/
	],
	[
		'a Build receipt from another run',
		() => {
			const build = structuredClone(completed.all.build);
			build[0].context.run_id = '4321';
			return build;
		},
		/Foreign source/
	],
	[
		'a Build receipt over a failed E2E history',
		() => {
			const build = structuredClone(completed.all.build);
			build[0].prior[2].cells[0].result = 'failure';
			return build;
		},
		/Stage role did not succeed/
	],
	[
		'a Build receipt with no E2E predecessor',
		() => {
			const build = structuredClone(completed.all.build);
			build[0].prior = build[0].prior.slice(0, 2);
			return build;
		},
		/prior stage/
	],
	[
		'a Build receipt claiming a Build predecessor',
		() => {
			const build = structuredClone(completed.all.build);
			build[0].prior.push(structuredClone(completed.all.testbuild[0].prior[3]));
			return build;
		},
		/prior stage/
	]
])
	check('test-build admission refuses ' + name, () => {
		const rows = receipts();
		assert.throws(() => admitTestbuild(rows), pattern);
	});
check('test-build admission refuses a missing, extra or failed predecessor aggregate', () => {
	const receipts = completed.all.build;
	assert.doesNotThrow(() => admitTestbuild(receipts, { 'package-macos': { result: 'success' } }));
	assert.throws(() => admitTestbuild(receipts, { launch: { result: 'success' } }), /Closed stage/);
	assert.throws(
		() => admitTestbuild(receipts, { 'e2e-hs': { result: 'success' } }),
		/Closed stage/
	);
	assert.throws(
		() =>
			admitTestbuild(receipts, {
				'e2e-hs': { result: 'success' },
				'package-macos': { result: 'success' }
			}),
		/Closed stage/
	);
	for (const result of ['failure', 'cancelled', 'skipped'])
		assert.throws(
			() => admitTestbuild(receipts, { 'package-macos': { result } }),
			/Direct predecessor aggregate/
		);
});
check('a rerun of Build alone keeps the earlier E2E history and still admits', () => {
	const build = completed.all.build.map((row) => ({ ...structuredClone(row), attempt: 2 }));
	const proof = admitTestbuild(build, needsOf('testbuild'), context, 2);
	assert.deepEqual(
		proof.chain.map((row) => [row.stage, Math.max(...row.cells.map((cell) => cell.attempt))]),
		[
			['unit', 1],
			['integration', 1],
			['e2e', 1],
			['build', 2]
		]
	);
	const receipt = roles.record(
		'testbuild',
		roles.plan('testbuild', context)[0],
		'success',
		proof,
		context,
		host(roles.plan('testbuild', context)[0]),
		2
	);
	assert.deepEqual(receipt.prior, proof.chain);
});
check('a Build older than its E2E predecessor is a backward lineage', () => {
	const e2e = completed.proof.chain[2].cells.map((row) => ({
		...structuredClone(row),
		attempt: 2
	}));
	assert.throws(
		() =>
			roles.validateChain(
				[
					structuredClone(completed.proof.chain[0]),
					structuredClone(completed.proof.chain[1]),
					{ stage: 'e2e', cells: e2e },
					{ stage: 'build', cells: structuredClone(completed.proof.chain[3].cells) }
				],
				'testbuild',
				context
			),
		/Backward predecessor attempt lineage/
	);
});
check('an E2E older than its Integration predecessor is a backward lineage', () => {
	const integration = completed.all.integration.map((row) => ({
		...structuredClone(row),
		attempt: 2
	}));
	const prior = roles.admit(
		'e2e',
		roles.displayPlan('e2e', context).matrix.lot[0],
		roles.displayPlan('e2e', context).metadata,
		needsOf('e2e'),
		context,
		2,
		() => integration
	);
	assert.throws(
		() =>
			roles.validateChain(
				[...prior.chain, { stage: 'e2e', cells: structuredClone(completed.proof.chain[2].cells) }],
				'build',
				context
			),
		/Backward predecessor attempt lineage/
	);
});
assert.equal(controls, 225, 'all prior 210 controls and fifteen stage graph controls execute');

// Launch lots: four launch jobs beside the cold bootstrap, each scenario once.
function checkLaunchLotLoop(workflow) {
	const steps = workflow.jobs.launch.steps.filter((step) =>
		(step.if ?? '').includes("env.MACOS_STAGE_ROLE == 'launch'")
	);
	const names = steps.map((step) => step.name);
	const fresh = names.indexOf('Record the fresh runner state before the first launch');
	const loop = names.indexOf('Install, launch and judge every scenario of the lot');
	assert.ok(fresh >= 0 && loop === fresh + 1, 'the fresh runner is recorded right before the lot');
	assert.match(steps[fresh].run, /macos_launch_reset_test\.py\n/);
	assert.match(
		steps[fresh].run,
		/macos_launch_reset\.py snapshot "\$RUNNER_TEMP\/launch-fresh-runner\.json"/
	);
	const run = steps[loop].run;
	assert.match(run, /read -r -a scenarios <<< "\$\{MACOS_STAGE_SCENARIO\/\/__\/ \}"/);
	const body = run.slice(run.indexOf('for scenario in "${scenarios[@]}"; do'));
	// The scenario runs with errexit in its own subshell; its failure is recorded, not fatal.
	assert.match(
		body,
		/\n\s+set \+e\n\s+\(set -euo pipefail; launch_one "\$scenario"\)\n\s+scenario_status=\$\?\n\s+set -e\n/
	);
	// The reset runs after every scenario, outside the scenario's own failure.
	assert.match(
		body,
		/scenario_status=\$\?[\s\S]*python3 tools\/diagnostics\/macos\/launch\/macos_launch_reset\.py restore "\$RUNNER_TEMP\/launch-fresh-runner\.json"\ndone\nexit "\$lot_status"/
	);
	for (const command of [
		'--ci-install "$RUNNER_TEMP/package" /Applications "$stamp"',
		'--scope macos-launch-appleevents',
		`python3 ${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_launch_gate.py /Applications/Ergoptia.app`,
		`node ${repoPaths.rel('tools.test')}/desktop-ci-evidence.cjs record-macos`
	])
		assert.equal(run.split(command).length, 2, command + ' runs once per scenario');
	assert.ok(!names.includes('Install the package the way a user does'));
}
/** The launch cells of both profiles, on the fixture's scenarios and the real ones. */
function checkLaunchCells() {
	// Each processor family launches every scenario once across its lots, the last
	// Apple silicon one on macOS 26; a release holds both families.
	const families = {
		appleSilicon: ['macos-15', 'macos-latest'],
		intel: ['macos-15-intel']
	};
	const gate = path.resolve(__dirname, '../diagnostics/macos/launch/macos_launch_gate.py');
	const profile = (name) =>
		JSON.parse(
			require('node:child_process')
				.execFileSync('python3', [gate, '--print-matrix', name], { encoding: 'utf8' })
				.replace(/^scenarios=/, '')
		);
	for (const scenarios of [context.scenarios, profile('ci'), profile('release')]) {
		const stage = roles.testbuildCells(scenarios);
		const beside = roles.appleLaunches(scenarios);
		assert.equal(stage.length + beside.length, 5, 'five macOS jobs, the runner budget');
		const launches = [...stage, ...beside].filter((cell) => cell.role === 'launch');
		for (const runners of Object.values(families))
			assert.deepEqual(
				launches
					.filter((cell) => runners.includes(cell.runner))
					.flatMap((cell) => roles.lotScenarios(cell.scenario)),
				scenarios
			);
		assert.deepEqual(
			[...new Set(launches.map((cell) => roles.HOSTS[cell.architecture].macos))].sort(),
			['15', '26'],
			'the launches cover macOS 15 and 26'
		);
		const newest = launches.filter((cell) => roles.macosName(cell.architecture) === 'macOS 26');
		assert.deepEqual(
			newest.map((cell) => cell.runner),
			['macos-latest']
		);
		for (const cell of newest)
			assert.ok(
				roles
					.lotScenarios(cell.scenario)
					.every((name) => !['clean', 'karabiner_config'].includes(name)),
				'no deferrable AppleEvent scenario launches on macOS 26'
			);
		assert.deepEqual(
			beside.filter(roles.receivesColdBootstrap).map((cell) => [cell.role, cell.runner]),
			[
				['launch', 'macos-latest'],
				['cold-bootstrap-native', 'macos-15']
			],
			'the cold bootstrap is received on macOS 26 and on macOS 15, once each'
		);
		assert.ok(!stage.some(roles.receivesColdBootstrap), 'Intel runs no MLX');
	}
}
check(
	'launch lots run every scenario once, four jobs at a time, from a proved fresh runner',
	() => {
		for (const [scenarios, sizes] of [
			[context.scenarios, [2, 1]],
			[Array.from({ length: 13 }, (_, index) => 's' + index), [7, 6]],
			[['clean'], [1]]
		]) {
			const lots = roles.launchLots(scenarios);
			assert.deepEqual(
				lots.map((lot) => lot.length),
				sizes
			);
			assert.deepEqual(lots.flat(), scenarios);
		}
		assert.throws(() => roles.launchLots(['a__b']), /lot separator/);
		checkLaunchCells();
		// A deferrable scenario in the macOS 26 lot, or a single Apple silicon
		// lot that would leave macOS 15 without a launch, refuses the plan.
		assert.throws(() => roles.appleLaunches(['upgraded', 'clean']), /cannot run on macOS 26/);
		assert.throws(() => roles.appleLaunches(['upgraded']), /macOS 15 and a macOS 26 lot/);
		const workflow = YAML.parse(
			fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'), 'utf8')
		);
		checkLaunchLotLoop(workflow);
		const loopName = 'Install, launch and judge every scenario of the lot';
		for (const [label, mutate] of [
			[
				'no reset after a scenario',
				(run) =>
					run.replace(
						`\n  python3 ${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_launch_reset.py restore "$RUNNER_TEMP/launch-fresh-runner.json"`,
						''
					)
			],
			['a scenario failure that stops the reset', (run) => run.replace('set +e\n', '')],
			[
				'one scenario per job',
				(run) => run.replace('${MACOS_STAGE_SCENARIO//__/ }', '$MACOS_STAGE_SCENARIO')
			]
		]) {
			const mutated = structuredClone(workflow);
			const step = mutated.jobs.launch.steps.find((candidate) => candidate.name === loopName);
			const before = step.run;
			step.run = mutate(step.run);
			assert.notEqual(step.run, before, label + ' must change the workflow');
			assert.throws(() => checkLaunchLotLoop(mutated), undefined, label);
		}
	}
);
assert.equal(controls, 226, 'all prior 225 controls and the launch lot control execute');

// Every macOS cell, job and repeated step states its macOS version from HOSTS.
check('macOS cells name their version from one host table and refuse another', () => {
	assert.deepEqual(
		Object.fromEntries(Object.entries(roles.HOSTS).map(([key, host]) => [key, host.runner])),
		{
			stubbed: 'ubuntu-latest',
			arm64: 'macos-15',
			amd64: 'macos-15-intel',
			host: 'macos-latest',
			host_amd64: 'macos-26-intel'
		}
	);
	const ctx = { ...context, event_name: 'workflow_dispatch' };
	for (const stage of ['e2e', 'testbuild']) {
		const displayed = roles.displayPlan(stage, ctx);
		for (const lot of displayed.matrix.lot) {
			const selected = displayed.metadata[lot];
			assert.equal(selected.runner, roles.HOSTS[selected.architecture].runner);
			if (roles.HOSTS[selected.architecture].macos)
				assert.ok(lot.includes(roles.macosName(selected.architecture)), lot + ' names its macOS');
		}
	}
	const build = roles.plan('build', context)[0];
	const workflow = YAML.parse(
		fs.readFileSync(path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'), 'utf8')
	);
	const packaging = workflow.jobs['package-macos'];
	assert.equal(packaging['runs-on'], build.runner);
	assert.equal(build.runner, 'macos-26-intel');
	assert.equal(packaging.name, 'Build (Ergoptia.app, ' + roles.macosName(build.architecture) + ')');
	const e2e = [...roles.plan('e2e', context), ...roles.applePlan('e2e', context)];
	const launcher = e2e.filter((cell) => cell.role === 'launcher-native');
	assert.deepEqual([launcher[0].runner, launcher.length], ['macos-latest', 1]);
	assert.ok(
		workflow.jobs['e2e-hs'].steps.some(
			(step) =>
				step.name === 'Run Swift launcher tests on ' + roles.macosName(launcher[0].architecture) &&
				step.if.includes("env.MACOS_STAGE_ROLE == 'launcher-native'")
		),
		'the repeated Swift run names its macOS'
	);
	const source = fs.readFileSync(
		path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'),
		'utf8'
	);
	assert.match(
		source,
		/deliberate cross-version coverage, not duplicated work; do not deduplicate\n# it\./
	);
	roles.confirmMacosVersion(build, '26.0.1');
	roles.confirmMacosVersion({ runner: 'macos-15-intel' }, '15.7');
	for (const [selected, version] of [
		[build, '15.6'],
		[{ runner: 'macos-15' }, '26.0'],
		[{ runner: 'ubuntu-latest' }, '15.6'],
		[build, 'Sequoia'],
		[build, '']
	])
		assert.throws(() => roles.confirmMacosVersion(selected, version));
});
assert.equal(controls, 227, 'all prior 226 controls and the macOS version control execute');

// Build builds, packages and signs. The shared action holds one test, the
// crash-on-launch guard of the release archive, for a caller that starts it on the
// build host; here every launch lot runs that guard. Every test of the
// build host runs in the E2E launcher cell, and the cold MLX bootstrap in the
// macOS 26 lot of Install and launch, from an application that lot builds.
const BUILD_TESTS = [
	/\bmacos_cold(?:_ollama)?_bootstrap\.py\b/,
	/\brecord-cold-macos\b/,
	/\bswift test\b/,
	/\bunittest\b/,
	/\btools\/test\/test-[\w-]+\.(?:cjs|py)\b/,
	/_test\.py\b/,
	/\btest_[\w]+\.(?:py|cjs)\b/,
	/\bplutil -lint\b/,
	/\brun_native\.py\b|\brun_ci_probe\.py\b|\brun_probe\.py\b/,
	/_native_test\.py\b|_receiving(?:_test)?\.py\b/
];
const BUILD_RECEIVERS = new Set(['Smoke test built Ergoptia.app (crash-on-launch guard)']);
const LAUNCH_GUARD = 'Start the release archive as an installation (crash-on-launch guard)';
const LOT_COLD_RECEIVER = 'Receive actual isolated cold native MLX bootstrap on macOS 26';
/**
 * Follows the local composite actions a job runs, as GitHub does: the build of
 * Build lives in the shared build-macos action (219235410f), so a test moved
 * into that action is still a test Build runs.
 * @param {object[]} steps Parsed steps of one workflow job.
 * @returns {object[]} The steps with each local action call followed by its steps.
 */
function withCompositeSteps(steps) {
	return steps.flatMap((step) => {
		if (!/^\.\/\.github\//.test(step.uses ?? '')) return [step];
		const action = YAML.parse(
			fs.readFileSync(path.resolve(__dirname, '../..', step.uses, 'action.yml'), 'utf8')
		);
		assert.equal(action.runs?.using, 'composite', step.uses + ' must be a composite action');
		assert.ok(action.runs.steps.length > 0, step.uses + ' must run steps');
		return [step, ...action.runs.steps];
	});
}

/**
 * Lists every Build step that runs a test instead of building, packaging or signing.
 * @param {object} workflow Parsed ci-macos.yml.
 * @returns {string[]}
 */
function buildTestProblems(workflow) {
	const found = [];
	for (const step of workflow.jobs['package-macos'].steps) {
		if (BUILD_RECEIVERS.has(step.name) && !/macos_cold/.test(step.run ?? '')) continue;
		if (BUILD_TESTS.some((pattern) => pattern.test(step.run ?? '')))
			found.push('Build runs a test: ' + (step.name ?? step.uses));
	}
	// The cold MLX bootstrap of macOS 26 is received once, by the macOS 26 lot.
	const lot = workflow.jobs.launch.steps.filter((step) => step.name === LOT_COLD_RECEIVER);
	if (
		lot.length !== 1 ||
		!/python3 tools\/diagnostics\/macos\/launch\/macos_cold_bootstrap\.py/.test(lot[0].run ?? '') ||
		!/record-cold-macos/.test(lot[0].run ?? '') ||
		!(lot[0].if ?? '').includes(
			"env.MACOS_STAGE_ROLE == 'launch' && (env.MACOS_STAGE_ARCHITECTURE == 'host' && "
		)
	)
		found.push('the macOS 26 launch lot must receive and record the cold MLX bootstrap');
	return found;
}
check(
	`Build only builds, ${repoPaths.rel('packages')} and signs; the launcher cell owns the build-host tests`,
	() => {
		const text = fs.readFileSync(
			path.resolve(__dirname, '../../.github/workflows/ci-macos.yml'),
			'utf8'
		);
		const workflow = YAML.parse(text);
		workflow.jobs['package-macos'].steps = withCompositeSteps(workflow.jobs['package-macos'].steps);
		assert.ok(
			workflow.jobs['package-macos'].steps.some((step) => BUILD_RECEIVERS.has(step.name)),
			'the shared build keeps its crash-on-launch guard'
		);
		const call = workflow.jobs['package-macos'].steps.find((step) =>
			step.uses?.endsWith('/build-macos')
		);
		assert.equal(call.with.launch_check, 'false', 'no panel answers on the build host');
		const guard = workflow.jobs.launch.steps.find((step) => step.name === LAUNCH_GUARD);
		assert.match(guard.if, /MACOS_STAGE_ROLE == 'launch' && \(inputs\.release && !cancelled\(\)\)/);
		assert.match(guard.run, /macos-release-launch\.py/);
		assert.match(guard.run, /exit "\$launch_status"/, 'its failure fails the lot');
		assert.deepEqual(buildTestProblems(workflow), []);
		const launcher = workflow.jobs['e2e-hs'].steps.filter((step) =>
			(step.if ?? '').includes("env.MACOS_STAGE_ROLE == 'launcher-native'")
		);
		for (const name of [
			'Run reporter lifecycle self-tests',
			'Run Swift launcher tests on macOS 26',
			'Run signed Hammerspoon program provider inventory',
			'Observe native notification constructors',
			'Observe native global application switcher',
			'Observe native Apple Shortcuts discovery',
			'Self-test the launch verdict'
		])
			assert.equal(launcher.filter((step) => step.name === name).length, 1, name);
		// The released launcher log is never left behind on the runner that builds it.
		const launcherLogs = appDirs.segments('logs.macos', 'macos').join('/');
		assert.equal(
			workflow.jobs['package-macos'].steps.some((step) => (step.run ?? '').includes(launcherLogs)),
			false
		);
		for (const name of [
			'Run Swift launcher tests on macOS 26',
			'Self-test the launch verdict',
			'Lint remap guardian LaunchAgent',
			'Observe native Apple Shortcuts discovery'
		]) {
			const moved = structuredClone(workflow);
			const step = moved.jobs['e2e-hs'].steps.find((candidate) => candidate.name === name);
			moved.jobs['package-macos'].steps.push(step);
			assert.ok(buildTestProblems(moved).length > 0, name + ' back in Build must refuse');
		}
		// The cold MLX bootstrap cannot return to Build, under its old name or any
		// other, and the macOS 26 lot cannot drop, skip or stop recording it.
		const coldStep = workflow.jobs.launch.steps.find((step) => step.name === LOT_COLD_RECEIVER);
		for (const [label, mutate] of [
			[
				'the cold receiver back in Build',
				(moved) => moved.jobs['package-macos'].steps.push(structuredClone(coldStep))
			],
			[
				'the old Build cold step',
				(moved) =>
					moved.jobs['package-macos'].steps.push({
						name: 'Receive actual cold native MLX bootstrap',
						run: `python3 ${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.py --app "$PWD/build/macos/Ergoptia.app" --output "$RUNNER_TEMP/native-cold-bootstrap"`
					})
			],
			[
				'the cold receiver hidden in the smoke test',
				(moved) => {
					const smoke = moved.jobs['package-macos'].steps.find((step) =>
						BUILD_RECEIVERS.has(step.name)
					);
					smoke.run += `\npython3 ${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.py --app x --output y\n`;
				}
			],
			[
				'the macOS 26 lot without the cold receiver',
				(moved) => {
					moved.jobs.launch.steps = moved.jobs.launch.steps.filter(
						(step) => step.name !== LOT_COLD_RECEIVER
					);
				}
			],
			[
				'the cold receiver on every lot',
				(moved) => {
					const step = moved.jobs.launch.steps.find((each) => each.name === LOT_COLD_RECEIVER);
					step.if = step.if.replace("env.MACOS_STAGE_ARCHITECTURE == 'host' && ", '');
				}
			],
			[
				'an unrecorded cold receipt',
				(moved) => {
					const step = moved.jobs.launch.steps.find((each) => each.name === LOT_COLD_RECEIVER);
					step.run = step.run.replace(
						/node tools\/test\/desktop-ci-evidence\.cjs record-cold-macos[^]*$/,
						''
					);
				}
			]
		]) {
			const moved = structuredClone(workflow);
			const before = JSON.stringify(moved);
			mutate(moved);
			assert.notEqual(JSON.stringify(moved), before, label + ' must change the workflow');
			assert.ok(buildTestProblems(moved).length > 0, label + ' must refuse');
		}
	}
);
// Outside a release, Build and every launch run after a red cell, and hand on no receipt.
{
	const unpublished = { release: false };
	const needs = (tests, archives = 'success') => ({
		'e2e-ollama-build': { result: archives },
		'e2e-hs': { result: tests }
	});
	assert.equal(roles.brokenChain('build', needs('success'), unpublished), null);
	assert.match(
		roles.brokenChain('build', needs('failure'), unpublished),
		/e2e-hs ended as failure/
	);
	assert.equal(roles.brokenChain('build', needs('failure'), { release: true }), null);
	assert.throws(() => roles.brokenChain('build', { 'e2e-hs': { result: 'failure' } }, unpublished));
	const built = (proven) => ({ 'package-macos': { result: 'success', outputs: { proven } } });
	assert.equal(roles.brokenChain('testbuild', built('true'), unpublished), null);
	assert.match(roles.brokenChain('testbuild', built('false'), unpublished), /earlier stage failed/);
	assert.equal(roles.brokenChain('testbuild', built('false'), { release: true }), null);
	// The other stages keep the strict chain: nothing starts the application there.
	assert.equal(roles.brokenChain('e2e', needs('failure'), unpublished), null);
}
assert.equal(controls, 228, 'all prior 227 controls and the Build purity control execute');

console.log('macos-stage-roles: ' + controls + ' controls passed');
