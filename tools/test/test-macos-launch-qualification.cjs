// tools/test/test-macos-launch-qualification.cjs
'use strict';

/** Portable qualification controls; no native Mac actor or process is invoked. */
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { spawnSync } = require('node:child_process');
const vm = require('node:vm');
const q = require('../ci/release/dev-release-qualification.cjs');
const { guardianRecord } = require('./fixtures/macos-guardian-receipt.cjs');
const { recordMac, verifyMacCells } = require('./desktop-ci-evidence.cjs');
const { appleLaunches, testbuildCells } = require('../ci/verdicts/macos-stage-roles.cjs');
const policy = JSON.parse(fs.readFileSync(q.POLICY_PATH, 'utf8'));
const scope = 'macos-launch-appleevents';
const now = '2026-10-09T00:00:00Z';
const sha = 'b188785e35752381a973b6753cee0efca887695a';
const context = {
	github_actions: 'true',
	repository: policy.repository,
	event_name: policy.event_name,
	ref: policy.ref,
	release: true,
	prerelease: policy.prerelease,
	channel: policy.channel,
	tag: policy.tag,
	version: policy.version
};
assert.equal(
	typeof q.launchQualificationReceipt,
	'function',
	'Explicit fifth-scope producer must be wired'
);
const profile = q.authorizeQualificationProfile(policy.id, context, now);
assert.deepEqual(q.deferredScopes(profile), [
	'windows-pac-full-url',
	'linux-window-receipts',
	'macos-brew-archive',
	'macos-shortcuts-discovery',
	scope
]);
const scenarios = [
	'clean',
	'karabiner_config',
	'upgraded',
	'source_logs',
	'symlink_config',
	'symlink_config_documents',
	'symlink_hammerspoon',
	'symlink_logs',
	'symlink_logs_dir',
	'tilde_paths',
	'dangling_logs',
	'configured_symlink',
	'plain_open',
	'symlinked_applications',
	'spaced_accented_path',
	'translocated'
];
const runners = ['macos-15', 'macos-15-intel'];
const timerContract = require('../diagnostics/macos/hammerspoon/hs_delayed_timer_contract.json');
const karabinerContract = require('../diagnostics/macos/hammerspoon/hs_karabiner_config_contract.json');
const { INSTALLED_ENGINE: installedExecutable } = require('./lib/installed-macos-engine.cjs');

/** Returns the startup-file delayed-timer proof a clean launch owes in every profile. */
function timerProof() {
	return {
		schema_version: 1,
		contract: timerContract.contract,
		runtime: 'native Hammerspoon',
		version: timerContract.runtime_version,
		complete: true,
		checks:
			Object.keys(timerContract.boolean_observations).length +
			Object.keys(timerContract.remaining_limits).length +
			Object.keys(timerContract.deliveries).length,
		nonce: 'a'.repeat(32),
		pid: 42,
		executable: installedExecutable,
		preference_restored: true
	};
}

/** Returns the startup-file Karabiner proof a karabiner_config launch owes in every profile. */
function karabinerProof() {
	return {
		...karabinerContract.summary_fixed,
		version: timerContract.runtime_version,
		nonce: 'b'.repeat(32),
		pid: 43,
		executable: installedExecutable,
		variant_count: karabinerContract.presets.length * karabinerContract.switches.length ** 2,
		manipulator_count: 480,
		preference_restored: true
	};
}
const modelRoot = path.resolve(os.tmpdir());
const owner = fs.mkdtempSync(path.join(modelRoot, 'ergopti-mac-launch-proposal-'));
const previousEnvironment = ['GITHUB_SHA', 'MATRIX_RUNNER'].map((name) => [
	name,
	process.env[name]
]);
let summary;
try {
	const archive = path.join(owner, 'archive.zip');
	const resultPath = path.join(owner, 'result.json');
	const output = path.join(owner, 'evidence.json');
	fs.writeFileSync(archive, 'inert owned archive model');
	let count = 0;
	function check(callback) {
		callback();
		count++;
	}
	const records = [];
	// The release launch layout, authored independently of the stage plan:
	// Apple silicon launches its first lot on macOS 15 and its last lot, which
	// holds no deferrable scenario, on macOS 26; Intel launches all on macOS 15.
	const layout = [
		...scenarios.map((scenario, index) => [index < 8 ? runners[0] : 'macos-latest', scenario]),
		...scenarios.map((scenario) => [runners[1], scenario])
	];
	// A deferrable scenario is refused on macOS 26; any other one records full there.
	for (const scenario of ['clean', 'karabiner_config'])
		check(() =>
			assert.throws(
				() => q.launchQualificationReceipt(profile, scenario, 'macos-latest', { source_sha: sha }),
				/Invalid Mac launch qualification row/
			)
		);
	for (const runner of ['ubuntu-latest', 'macos-14', ''])
		check(() =>
			assert.throws(
				() => q.launchQualificationReceipt(profile, 'plain_open', runner, { source_sha: sha }),
				/Invalid Mac launch qualification row/
			)
		);
	for (const [runner, scenario] of layout) {
		{
			const receipt = q.launchQualificationReceipt(profile, scenario, runner, { source_sha: sha });
			check(() => {
				const admitted = q.validateLaunchQualificationReceipt(
					receipt,
					scenario,
					runner,
					sha,
					context,
					now
				);
				assert.equal(
					receipt.status,
					['clean', 'karabiner_config'].includes(scenario) ? 'deferred' : 'full'
				);
				assert.equal(receipt.qualified, false);
				assert.equal(Boolean(admitted), receipt.status === 'deferred');
			});
			if (receipt.status === 'deferred') {
				process.env.GITHUB_SHA = sha;
				process.env.MATRIX_RUNNER = runner;
				// A deferral covers only the AppleEvent consent boundary: the
				// startup-file feature proof stays mandatory in the deferred record.
				const proofKey = scenario === 'clean' ? 'native_delayed_timer' : 'native_karabiner_config';
				const result = {
					scenario,
					failures: [],
					qualification: receipt,
					native_qualified: false,
					[proofKey]: scenario === 'clean' ? timerProof() : karabinerProof()
				};
				fs.writeFileSync(resultPath, JSON.stringify(result));
				check(() => assert.throws(() => recordMac(resultPath, archive, output), /Explicit launch/));
				const withoutProof = { ...result };
				delete withoutProof[proofKey];
				fs.writeFileSync(resultPath, JSON.stringify(withoutProof));
				check(() =>
					assert.throws(
						() =>
							recordMac(resultPath, archive, output, {
								qualificationContext: context,
								qualificationNow: now
							}),
						/Missing native/
					)
				);
				fs.writeFileSync(resultPath, JSON.stringify(result));
				check(() =>
					recordMac(resultPath, archive, output, {
						qualificationContext: context,
						qualificationNow: now
					})
				);
				const record = JSON.parse(fs.readFileSync(output, 'utf8'));
				check(() => assert.deepEqual(record[proofKey], result[proofKey]));
				records.push(record);
				for (const update of [
					{ qualified: true },
					{ source_sha: 'a'.repeat(40) },
					{ scenario: 'upgraded' },
					{ runner: runner === runners[0] ? runners[1] : runners[0] },
					{ unknown: true }
				]) {
					check(() =>
						assert.throws(() =>
							q.validateLaunchQualificationReceipt(
								{ ...receipt, ...update },
								scenario,
								runner,
								sha,
								context,
								now
							)
						)
					);
				}
				for (const update of [
					{ failures: ['original lifecycle failure'] },
					{ native_qualified: true },
					{ [proofKey]: {} },
					{ [proofKey]: { ...result[proofKey], preference_restored: false } }
				]) {
					fs.writeFileSync(resultPath, JSON.stringify({ ...result, ...update }));
					check(() =>
						assert.throws(() =>
							recordMac(resultPath, archive, output, {
								qualificationContext: context,
								qualificationNow: now
							})
						)
					);
				}
			} else {
				records.push({
					schema_version: 1,
					platform: 'macos',
					sha,
					runner,
					scenario,
					package_sha256: records[0].package_sha256,
					failures: []
				});
			}
		}
	}
	// Reuse the independently authored oracle without running its test module.
	const coldFactory = fs
		.readFileSync(path.join(__dirname, 'test-desktop-ci-evidence.cjs'), 'utf8')
		.match(/^function coldBootstrapRecord\(\) \{[\s\S]*?^\}/m);
	assert.ok(coldFactory, 'The independent cold-bootstrap receipt factory must exist');
	const coldBootstrap = JSON.parse(
		JSON.stringify(
			vm.runInNewContext('(' + coldFactory[0] + ')()', {
				fs,
				path,
				crypto: require('node:crypto'),
				repoPaths: require('../lib/repo-paths.cjs'),
				__dirname
			})
		)
	);
	coldBootstrap.sha = sha;
	coldBootstrap.receipt.sha = sha;
	coldBootstrap.receipt.build_commit = sha;
	// Both processors: the lane's verdict judges the Intel cells, and the one of Apple
	// silicon its own, through this same check.
	const cells = [...testbuildCells(scenarios), ...appleLaunches(scenarios)];
	const verify = (value) =>
		verifyMacCells(cells, value, sha, value.qualificationContext, value.qualificationNow);
	const state = {
		evidence: records,
		// The macOS 15 cold cell and the macOS 26 lot each record one receipt.
		coldBootstrap: [coldBootstrap, { ...coldBootstrap, runner: 'macos-latest' }],
		guardian: cells
			.filter((cell) => cell.role === 'launch')
			.map((cell) => guardianRecord(sha, cell.runner, cell.scenario)),
		qualificationContext: context,
		qualificationNow: now
	};
	check(() => verify(state));
	check(() => assert.equal(records.filter((record) => record.qualification).length, 4));
	check(() => assert.throws(() => verify({ ...state, qualificationContext: null })));
	check(() => assert.throws(() => verify({ ...state, evidence: records.slice(1) })));
	check(() => assert.throws(() => verify({ ...state, evidence: [...records, records[0]] })));
	check(() =>
		assert.throws(() =>
			verify({
				...state,
				evidence: records.map((record, index) =>
					index === 4 ? { ...record, failures: ['original error'] } : record
				)
			})
		)
	);
	const badContexts = [
		['github_actions', ''],
		['ref', 'refs/heads/main'],
		['event_name', 'pull_request'],
		['release', false],
		['version', '0.0.0-dev.158'],
		['tag', 'v0.0.0-dev.158']
	];
	for (const [key, value] of badContexts) {
		const bad = { ...context, [key]: value };
		check(() => assert.equal(q.resolveQualificationProfile(bad, now), null));
		check(() => assert.throws(() => verify({ ...state, qualificationContext: bad })));
	}
	check(() => assert.throws(() => verify({ ...state, qualificationNow: policy.expires_at })));
	check(() =>
		assert.throws(() =>
			q.validatePolicy({
				...policy,
				scopes: {
					...policy.scopes,
					[scope]: {
						...policy.scopes[scope],
						scenarios: [...policy.scopes[scope].scenarios, 'plain_open']
					}
				}
			})
		)
	);
	check(() => assert.throws(() => q.parseClosedJson('{"scope":"x","scope":"x"}')));
	const receipt = q.launchQualificationReceipt(profile, 'clean', runners[0], { source_sha: sha });
	const modelInput = path.join(owner, 'python-input.json');
	const commandSource = fs.readFileSync(
		path.resolve(__dirname, '../ci/release/dev-release-qualification.cjs'),
		'utf8'
	);
	const environment = {
		GITHUB_ACTIONS: 'true',
		GITHUB_REPOSITORY: context.repository,
		GITHUB_EVENT_NAME: context.event_name,
		GITHUB_REF: context.ref,
		GITHUB_SHA: sha,
		ERGOPTI_DEV_RELEASE_RELEASE: 'true',
		ERGOPTI_DEV_RELEASE_PRERELEASE: context.prerelease,
		ERGOPTI_DEV_RELEASE_CHANNEL: context.channel,
		ERGOPTI_DEV_RELEASE_TAG: context.tag,
		ERGOPTI_DEV_RELEASE_VERSION: context.version
	};
	function commandModel(env, stamp, extra = []) {
		const output = path.join(owner, 'cli-receipt.json');
		const modelModule = { exports: {} };
		const modelRequire = (name) => require(name);
		modelRequire.main = modelModule;
		const modelProcess = {
			argv: [
				'node',
				'helper',
				'--scope',
				scope,
				'--scenario',
				'clean',
				'--runner',
				runners[0],
				'--receipt',
				output,
				...extra
			],
			env,
			exitCode: 0
		};
		class ModelDate extends Date {
			constructor(...args) {
				super(...(args.length ? args : [stamp]));
			}
		}
		vm.runInNewContext(commandSource, {
			require: modelRequire,
			module: modelModule,
			__dirname: path.resolve(__dirname, '../ci/release'),
			process: modelProcess,
			Date: ModelDate,
			console: { log() {}, error() {} }
		});
		return { status: modelProcess.exitCode, receipt: JSON.parse(fs.readFileSync(output, 'utf8')) };
	}
	check(() => {
		const actual = commandModel(environment, now);
		assert.equal(actual.status, 0);
		assert.deepEqual(actual.receipt, receipt);
	});
	for (const update of [
		{ GITHUB_ACTIONS: '' },
		{ GITHUB_REF: 'refs/heads/main' },
		{ GITHUB_EVENT_NAME: 'pull_request' },
		{ ERGOPTI_DEV_RELEASE_VERSION: '0.0.0-dev.158' },
		{ ERGOPTI_DEV_RELEASE_TAG: 'v0.0.0-dev.158' }
	]) {
		check(() => {
			const actual = commandModel({ ...environment, ...update }, now);
			assert.equal(actual.status, 0);
			assert.equal(actual.receipt.status, 'full');
			assert.equal(actual.receipt.profile_id, null);
			assert.equal(actual.receipt.qualified, false);
		});
	}
	check(() => assert.equal(commandModel(environment, policy.expires_at).receipt.status, 'full'));
	check(() => assert.equal(commandModel(environment, now, ['--scope', 'unknown']).status, 1));
	fs.writeFileSync(
		modelInput,
		JSON.stringify({
			receipt,
			source: path.resolve(__dirname, '../diagnostics/macos/launch/macos_launch_gate.py')
		})
	);
	const python = process.platform === 'win32' ? 'python' : 'python3';
	const model = spawnSync(
		python,
		[path.join(__dirname, 'macos_launch_qualification_model.py'), modelInput],
		{ encoding: 'utf8', timeout: HANG_BOUND_MS }
	);
	assert.equal(model.error, undefined);
	assert.equal(model.status, 0, model.stderr + model.stdout);
	const result = JSON.parse(model.stdout);
	assert.equal(result.native_calls, 0);
	assert.equal(result.controls, 19);
	summary = {
		controls: count,
		python_controls: result.controls,
		native_calls: 0,
		native_qualified: false,
		model_owner: owner
	};
} finally {
	for (const [name, value] of previousEnvironment) {
		if (value === undefined) delete process.env[name];
		else process.env[name] = value;
	}
	const relative = path.relative(modelRoot, path.resolve(owner));
	assert(relative && !relative.startsWith('..') && !path.isAbsolute(relative));
	assert(path.basename(owner).startsWith('ergopti-mac-launch-proposal-'));
	fs.rmSync(owner, { recursive: true, force: false });
}
console.log(JSON.stringify({ ...summary, environment_restored: true, model_retired: true }));
