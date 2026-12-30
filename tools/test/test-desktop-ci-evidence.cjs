// tools/test/test-desktop-ci-evidence.cjs

/**
 * ==============================================================================
 * MODULE: Desktop CI Verdict Regression Tests
 * DESCRIPTION:
 * Rejects missing or failed launch observations, incorrect commits and incomplete
 * matrices. Pins the parallel shared-core gate and the published-byte boundary.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const assert = require('node:assert/strict');
const repoPaths = require('../lib/repo-paths.cjs');
const {
	verify,
	verifyWindowsStartup,
	recordMac,
	recordWindows,
	recordWindowsUpgrade
} = require('./desktop-ci-evidence.cjs');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const crypto = require('node:crypto');
const timerContract = require('../diagnostics/macos/hammerspoon/hs_delayed_timer_contract.json');
const karabinerContract = require('../diagnostics/macos/hammerspoon/hs_karabiner_config_contract.json');
const { INSTALLED_ENGINE } = require('./lib/installed-macos-engine.cjs');
const pipeline = require('./ci-full-default.cjs');
const START = require('./fixtures/lane-start-conditions.cjs');
const Mac = require('./fixtures/macos-stage-source.cjs');
const MacRoles = require('../ci/verdicts/macos-stage-roles.cjs');
const { guardianReceipt, guardianRecord } = require('./fixtures/macos-guardian-receipt.cjs');

/** Checks actual stage metadata and the typed matrix producer used by that stage. */
/** XCTest classes the SDK accepted-owner step runs, in its census order. */
const SDK_XCTEST_CLASSES = [
	'ManagedOllamaAPIWorkerTests',
	'ManagedPTYWorkerTests',
	'ManagedImageAliasTests',
	'OwnedSuspendedImageTests',
	'ManagedListenerPathIdentityTests',
	'ManagedNetworkBootstrapTests'
];

/**
 * Counts the test methods each XCTestCase class declares in the launcher test
 * sources, so the macOS-only census in ci-macos.yml is checked on every host.
 * @param {string[]} classes - The class names to count.
 * @returns {Record<string, number>} The test method count per class.
 */
function xctestCensus(classes) {
	const directory = repoPaths.abs('ergoptia.macos', 'launcher/Tests/ErgoptiPlusTests');
	const counts = Object.fromEntries(classes.map((name) => [name, 0]));
	const declared = new Set();
	for (const file of fs.readdirSync(directory).filter((name) => name.endsWith('.swift'))) {
		let owner = null;
		for (const line of fs.readFileSync(path.join(directory, file), 'utf8').split('\n')) {
			const opened = /^(?:final )?class (\w+)\s*:\s*XCTestCase\b|^extension (\w+)\b/.exec(line);
			if (opened) {
				owner = opened[1] || opened[2];
				if (opened[1]) declared.add(owner);
				continue;
			}
			if (/^(?:(?:private|fileprivate|final) )*(?:class|struct|enum|actor|protocol) /.test(line))
				owner = null;
			else if (owner in counts && /^\s*func test\w*\s*\(\s*\)/.test(line)) counts[owner]++;
		}
	}
	for (const name of classes) {
		assert.ok(declared.has(name), `${name} must be an XCTestCase in the launcher tests`);
		assert.ok(counts[name] > 0, `${name} must declare at least one test`);
	}
	return counts;
}

/**
 * Requires the SDK step to pin each class census and the total to the source.
 * @param {string} step - The workflow step body.
 * @param {Record<string, number>} census - The test method count per class.
 */
function receiveSdkCensus(step, census) {
	const lines = step.split('\n');
	let total = 0;
	for (const name of SDK_XCTEST_CLASSES) {
		const suite = lines.findIndex((line) => line.includes(`Test Suite '${name}' passed`));
		assert.ok(suite >= 0, `${name} suite line`);
		assert.ok(
			lines[suite + 1].includes(`'Executed ${census[name]} tests, with 0 failures'`),
			`${name} census must be ${census[name]}: ${lines[suite + 1].trim()}`
		);
		total += census[name];
	}
	assert.ok(
		step.includes(`grep -Fq 'Executed ${total} tests, with 0 failures' "$transcript"`),
		`SDK step total must be ${total}`
	);
}

function macRoleBody(body, role, expectedCount) {
	const parent = role === 'cold-bootstrap-native' ? 'package-macos' : 'integration-hs';
	const build = role === 'managed-ollama-build';
	const matrix =
		role === 'cold-bootstrap-native'
			? 'testbuild_matrix'
			: build
				? 'e2e_ollama_build_matrix'
				: 'e2e_matrix';
	const metadata = role === 'cold-bootstrap-native' ? 'testbuild_metadata' : 'e2e_metadata';
	const selected = `fromJSON(needs.${parent}.outputs.${metadata})[matrix.lot]`;
	// Each stage waits for the one before it, which supplies its lot plan. A
	// matrix cell cannot need another cell, so the E2E cells that receive a
	// managed Ollama build also need the job of the builds.
	const predecessors =
		role === 'cold-bootstrap-native' || build ? [parent] : [parent, 'e2e-ollama-build'];
	assert.equal(pipeline.field(body, 'needs'), predecessors.map((need) => '- ' + need).join(' '));
	assert.deepEqual(pipeline.needsOf(body), predecessors);
	assert.equal(pipeline.field(body, 'runs-on'), '${{ ' + selected + '.runner }}');
	assert.equal(pipeline.field(body, 'timeout-minutes'), '${{ ' + selected + '.timeout_minutes }}');
	assert.equal(
		pipeline.field(body, 'if'),
		role === 'cold-bootstrap-native'
			? START.launch
			: predecessors.length === 1
				? null
				: require('./fixtures/macos-stage-source.cjs').E2E_CONDITION
	);
	assert.equal(pipeline.field(body, 'continue-on-error'), null);
	assert.equal(
		pipeline.field(body, 'strategy'),
		'fail-fast: false matrix: ${{ fromJSON(needs.' + parent + '.outputs.' + matrix + ') }}'
	);
	assert.equal(
		pipeline.field(body, 'env'),
		[
			'MACOS_STAGE_LOT: ${{ matrix.lot }}',
			'MACOS_STAGE_METADATA: ${{ needs.' + parent + '.outputs.' + metadata + ' }}',
			'MACOS_STAGE_CELL: ${{ toJSON(' + selected + ') }}',
			...['role', 'runner', 'architecture', 'scenario'].map(
				(key) => 'MACOS_STAGE_' + key.toUpperCase() + ': ${{ ' + selected + '.' + key + ' }}'
			)
		].join(' ')
	);
	const stage = role === 'cold-bootstrap-native' ? 'testbuild' : 'e2e';
	const producer = pipeline.job(parent);
	for (const output of [matrix, metadata])
		assert.ok(
			pipeline
				.field(producer, 'outputs')
				.includes(output + ': ${{ steps.stage-plan.outputs.' + output + ' }}')
		);
	const planners = pipeline
		.steps(producer)
		.filter((step) => pipeline.stepField(step.body, 'id') === 'stage-plan');
	assert.equal(planners.length, 1);
	assert.equal(
		pipeline.stepField(planners[0].body, 'run'),
		`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs plan ` + stage
	);
	assert.equal(pipeline.stepField(planners[0].body, 'if'), null);
	assert.equal(pipeline.stepField(planners[0].body, 'continue-on-error'), null);
	const admission = pipeline.step(body, 'Admit complete successful predecessor stage');
	assert.match(admission, /^          MACOS_STAGE_NEEDS: \$\{\{ toJSON\(needs\) \}\}$/m);
	assert.ok(
		pipeline
			.stepField(admission, 'run')
			.startsWith(
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs admit ` + stage + ' '
			)
	);
	assert.equal(pipeline.stepField(admission, 'if'), null);
	assert.equal(pipeline.stepField(admission, 'continue-on-error'), null);
	const record = pipeline.step(body, 'Record actual stage role outcome — ${{ matrix.lot }}');
	assert.equal(
		pipeline.stepField(record, 'if'),
		stage === 'testbuild'
			? "${{ always() && steps.stage-admission.outputs.proven != 'false' }}"
			: 'always()'
	);
	assert.ok(
		pipeline
			.stepField(record, 'run')
			.startsWith(
				`node ${repoPaths.rel('tools.ci')}/verdicts/macos-stage-roles.cjs record ` + stage + ' '
			)
	);
	const context = {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release: true,
		complete: true,
		scenarios: ['clean', 'karabiner_config', 'upgraded']
	};
	const rows = ['plan', 'applePlan']
		.flatMap((plan) =>
			MacRoles[plan](role === 'cold-bootstrap-native' ? 'testbuild' : 'e2e', context)
		)
		.filter((row) => row.role === role);
	const expected =
		role === 'cold-bootstrap-native'
			? [['macos-15', 'arm64', 90]]
			: role === 'managed-ollama-native'
				? [
						// Intel runs its XCTest cohorts beside the runtime receiving,
						// and the Intel chain takes the first runners.
						['macos-15-intel', 'amd64', 'xctest', 45],
						['macos-15-intel', 'amd64', 'runtime', 60],
						['macos-15', 'arm64', '', 60]
					]
				: [
						['macos-15-intel', 'amd64', '', 60],
						['macos-15', 'arm64', '', 60]
					];
	assert.deepEqual(
		rows.map((row) =>
			role === 'cold-bootstrap-native'
				? [row.runner, row.architecture, row.timeout_minutes]
				: [row.runner, row.architecture, row.scenario, row.timeout_minutes]
		),
		expected
	);
	const steps = Mac.selected(body, role);
	assert.equal(steps.length, expectedCount, 'Every original role step retains admission');
	return '    steps:\n' + steps.map((step) => step.body).join('\n');
}
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { displayPlan } = require('../ci/scope/js-feature-matrix.cjs');
const {
	healthyUpgrade,
	runContractCases,
	runBoundaryCases
} = require('./test-compiled-save-upgrade.cjs');

/** Returns the measured native admission summary that every clean launch owes. */
function timerSummary() {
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
		executable: INSTALLED_ENGINE,
		preference_restored: true
	};
}

/** Declares the complete private-file native qualification admission receipt. */
function karabinerSummary() {
	return {
		...karabinerContract.summary_fixed,
		version: '1.1.1',
		nonce: 'a'.repeat(32),
		pid: 42,
		executable: INSTALLED_ENGINE,
		variant_count: 8,
		manipulator_count: 480,
		preference_restored: true
	};
}

/** Returns the parent observation and the receipt from the exact compiled child. */
function windowsStartup() {
	const nonce = 'c'.repeat(32);
	const executable = 'C:\\private\\Ergoptia.exe';
	return {
		nonce,
		pid: 42,
		executable,
		launched_sha256: 'b'.repeat(64),
		exit_code: 0,
		log_files: 1,
		logged_errors: [],
		receipt: {
			schema_version: 1,
			nonce,
			pid: 42,
			executable,
			compiled: true,
			build_commit: 'a'.repeat(40),
			bundle_identity: '0.0.0-dev\n' + 'a'.repeat(40),
			phase: 'ready',
			driver_ready: true,
			menu_ready: true,
			logs_flushed: true
		}
	};
}

/** An independently authored cold native receipt; this never executes macOS. */
function coldBootstrapRecord() {
	const hash = (relative) =>
		crypto
			.createHash('sha256')
			.update(fs.readFileSync(path.resolve(__dirname, '../..', relative)))
			.digest('hex');
	const paths = [
		'/Applications/Xcode.app/Contents/Developer/usr/bin/python3',
		'/Library/Frameworks/Python.framework/Versions/Current/bin/python3',
		'/opt/homebrew/bin/python3',
		'/opt/homebrew/bin/uv',
		'/usr/bin/python3',
		'/usr/bin/uv',
		'/usr/local/bin/python3',
		'/usr/local/bin/uv'
	];
	const profile =
		'(version 1)\n(allow default)\n(deny file-read* process-exec\n' +
		'  (literal "/Applications/Xcode.app/Contents/Developer/usr/bin/python3")\n' +
		'  (literal "/Library/Frameworks/Python.framework/Versions/Current/bin/python3")\n' +
		'  (literal "/opt/homebrew/bin/python3")\n  (literal "/opt/homebrew/bin/uv")\n' +
		'  (literal "/usr/bin/python3")\n  (literal "/usr/bin/uv")\n' +
		'  (literal "/usr/local/bin/python3")\n  (literal "/usr/local/bin/uv")\n)\n';
	const nonce = '01234567-89ab-cdef-0123-456789abcdef';
	const sources = Object.fromEntries(
		[
			'macos/ai/engine/network-retry.sh',
			'macos/ai/engine/ensure-mlx-deps.sh',
			'macos/ai/engine/managed_bootstrap_http.py',
			'macos/ai/engine/local_servers/mlx_deps_checker.lua',
			'macos/ai/engine/uv-release.sh',
			'macos/ai/engine/managed-python-release.sh',
			'macos/ai/engine/managed-python-downloads.json',
			'macos/ai/adapters/native_bootstrap_pty.lua',
			'macos/ai/adapters/python_interpreter.lua',
			'macos/core/network/adapters/native_http.py',
			'common/core/network/adapters/python_network_proxy_policy.py',
			'common/core/lifecycle/engine/core/native_pty_receipt.lua',
			'common/core/network/data/proxy_policy.json',
			'common/core/network/data/download_retry.json',
			'common/ai/data/managed_python_release.json',
			'common/core/text/data/identifiers.sh',
			'macos/uv.lock',
			'macos/pyproject.toml'
		].map((relative) => [relative, hash(`${repoPaths.rel('ergoptia', 'src')}/` + relative)])
	);
	return {
		schema_version: 1,
		contract: 'macos-native-cold-bootstrap-v1',
		runner: 'macos-15',
		sha: 'a'.repeat(40),
		receipt: {
			version: 1,
			status: 'passed',
			sha: 'a'.repeat(40),
			build_commit: 'a'.repeat(40),
			platform: 'darwin',
			architecture: 'arm64',
			runtime_environment: 'controlled isolated cold environment',
			signature_verified: true,
			uv: 'uv 0.13.17',
			python: '3.11.18',
			imports: 'passed',
			helpers_retired: true,
			cleanup: true,
			managed_runtime_isolated_exec: true,
			launcher_sha256: '1'.repeat(64),
			hammerspoon_sha256: '2'.repeat(64),
			official_hammerspoon: {
				version: '1.1.1',
				sha256: '11bb1c90faf5427f37c7bd4fe7eab9774ae43e1d5cb020c5b3088dac32849efa',
				bytes: 9704557
			},
			sources,
			diagnostics: {
				[`${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.lua`]: hash(
					`${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.lua`
				),
				[`${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.py`]: hash(
					`${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.py`
				)
			},
			fingerprint: sources['macos/pyproject.toml'] + ':' + sources['macos/uv.lock'],
			isolation: {
				profile_sha256: crypto.createHash('sha256').update(profile).digest('hex'),
				paths,
				host_files_preserved: true,
				observations: [
					{
						path: '/usr/bin/python3',
						sha256: '3'.repeat(64),
						device: '27',
						inode: '123',
						bytes: 1234,
						read_denied: true,
						native: true,
						exec_denied: true
					}
				]
			},
			caller: {
				version: 1,
				success: true,
				state: 'ready',
				runtime_installed: true,
				runtime: 'native Hammerspoon',
				tasks: 1,
				absent_python_selected: true,
				python_resolver: 'unmodified production resolver',
				python_state: 'python_missing',
				native_python_candidates_count: 0,
				denied_runtime_paths: paths,
				receipt_retired: true,
				receipt_removed: true,
				worker_status: 0,
				source_sha256: sources['macos/ai/engine/ensure-mlx-deps.sh'],
				native_cli: ['--managed-pty-worker', '1800000'],
				worker_pid: 123,
				receipt_path: '/private/owned/retired-receipt',
				nonce,
				physical_receipt: {
					version: 1,
					nonce,
					state: 'retired',
					group_retired: true,
					guardian_reaped: true,
					pty_eof: true,
					handles_closed: true,
					status_valid: true,
					exit_status: 0,
					worker_status: 0,
					source_admitted: true
				}
			}
		}
	};
}

for (const platform of ['windows', 'macos']) {
	for (const release of [false, true]) {
		const jobs =
			platform === 'windows'
				? ['test-ahk', 'integration-ahk', 'e2e-ahk', 'package-windows', 'launch-windows']
				: [
						'test-hs',
						'integration-hs',
						'e2e-hs',
						'package-macos',
						'launch',
						'managed-ollama-native'
					];
		const scenarios =
			platform === 'windows' ? ['startup'] : ['clean', 'karabiner_config', 'upgraded'];
		// Independently authored lots: this verdict judges Intel alone, in a release too.
		const lots = [
			['macos-15-intel', 'clean__karabiner_config'],
			['macos-15-intel', 'upgraded']
		];
		const layout =
			platform === 'windows'
				? [['windows-latest', 'startup']]
				: lots.flatMap(([runner, lot]) => lot.split('__').map((scenario) => [runner, scenario]));
		const coldOn = (runner) => ({ ...coldBootstrapRecord(), runner });
		const state = {
			platform,
			release,
			scenarios,
			sha: 'a'.repeat(40),
			coldBootstrap: [],
			guardian:
				platform === 'macos'
					? lots.map(([runner, lot]) => ({ ...guardianRecord(), runner, lot }))
					: [],
			needs: Object.fromEntries(jobs.map((job) => [job, { result: 'success' }])),
			evidence: layout.map(([runner, scenario]) => ({
				schema_version: 1,
				platform,
				runner,
				scenario,
				sha: 'a'.repeat(40),
				package_sha256: 'b'.repeat(64),
				failures: [],
				marker_seen: true,
				crashed_early: false,
				...(platform === 'windows'
					? {
							native_startup: windowsStartup(),
							compiled_upgrade: healthyUpgrade()
						}
					: {}),
				...(platform === 'macos' && scenario === 'clean'
					? { native_delayed_timer: timerSummary() }
					: {}),
				...(platform === 'macos' && scenario === 'karabiner_config'
					? { native_karabiner_config: karabinerSummary() }
					: {})
			}))
		};
		verify(state);
		const rejects = (mutate) => {
			const changed = structuredClone(state);
			mutate(changed);
			assert.throws(() => verify(changed));
		};
		for (const job of jobs) {
			for (const status of ['failure', 'cancelled', 'skipped', undefined]) {
				rejects((value) => {
					value.needs[job].result = status;
				});
			}
			rejects((value) => {
				delete value.needs[job];
			});
		}
		rejects((value) => value.evidence.pop());
		rejects((value) => value.evidence.push(value.evidence[0]));
		if (platform === 'macos') {
			// A scenario launched on another runner than its lot, a missing,
			// duplicate or foreign cold receipt: the plan's exact sets refuse.
			rejects((value) => {
				value.evidence[2].runner = 'macos-15';
			});
			rejects((value) => {
				value.evidence[0].runner = 'macos-latest';
			});
			// What the Apple silicon cells left is another verdict's, be it red.
			const beside = { ...structuredClone(state), coldBootstrap: [coldOn('macos-latest')] };
			beside.guardian.push({
				...guardianRecord(),
				runner: 'macos-15',
				lot: 'clean__karabiner_config'
			});
			beside.evidence.push({ ...beside.evidence[0], runner: 'macos-15', failures: ['crash'] });
			verify(beside);
			rejects((value) => value.coldBootstrap.push(coldOn('macos-15-intel')));
			// One guardian acceptance per lot: none missing, duplicated, moved to
			// another runner, from another commit or with a failed step.
			rejects((value) => value.guardian.pop());
			rejects((value) => value.guardian.push(structuredClone(value.guardian[0])));
			rejects((value) => {
				value.guardian[0].runner = 'macos-latest';
			});
			rejects((value) => {
				value.guardian[0].sha = 'c'.repeat(40);
			});
			rejects((value) => {
				value.guardian[0].receipt.unregistration_verified = false;
			});
		}
		rejects((value) => {
			value.evidence[0].sha = 'c'.repeat(40);
		});
		rejects((value) => {
			value.evidence[0].failures = ['crash'];
		});
		rejects((value) => {
			value.evidence[0].scenario = 'unknown';
		});
		rejects((value) => {
			value.evidence[0].package_sha256 = '';
		});
		if (platform === 'windows') {
			rejects((value) => {
				delete value.evidence[0].compiled_upgrade;
			});
			rejects((value) => {
				const launch = value.evidence[0].compiled_upgrade.launches[0];
				launch.native_startup.nonce = value.evidence[0].native_startup.nonce;
				launch.native_startup.receipt.nonce = launch.native_startup.nonce;
				launch.full_save.nonce = launch.native_startup.nonce;
			});
			rejects((value) => {
				delete value.evidence[0].native_startup;
			});
			for (const [field, replacement] of [
				['exit_code', 1],
				['exit_code', null],
				['log_files', 0],
				['logged_errors', ['ERROR during boot']],
				['nonce', 'd'.repeat(32)],
				['pid', 43],
				['executable', 'C:\\foreign\\Ergoptia.exe'],
				['launched_sha256', 'd'.repeat(64)]
			])
				rejects((value) => {
					value.evidence[0].native_startup[field] = replacement;
				});
			for (const [field, replacement] of [
				['compiled', false],
				['build_commit', 'd'.repeat(40)],
				['bundle_identity', 'old\n' + 'd'.repeat(40)],
				['phase', 'input-init'],
				['driver_ready', false],
				['menu_ready', false],
				['logs_flushed', false],
				['nonce', 'd'.repeat(32)],
				['pid', 43],
				['executable', 'C:\\foreign\\Ergoptia.exe']
			])
				rejects((value) => {
					value.evidence[0].native_startup.receipt[field] = replacement;
				});
			for (const field of Object.keys(windowsStartup().receipt))
				rejects((value) => {
					delete value.evidence[0].native_startup.receipt[field];
				});
			rejects((value) => {
				value.evidence[0].marker_seen = false;
			});
			rejects((value) => {
				value.evidence[0].crashed_early = true;
			});
		} else {
			for (const [field, replacement] of [
				['complete', false],
				['variant_count', 7],
				['manipulator_count', 0],
				['publication_scope', 'runtime-active'],
				['lease_initialized', true],
				['private_source_restored', false],
				['codec_independent', false],
				['native_equal_values_shared', false],
				['preference_restored', false],
				['nonce', ''],
				['pid', 0],
				['executable', '/foreign/Hammerspoon']
			])
				rejects((value) => {
					value.evidence.find(
						(record) => record.scenario === 'karabiner_config'
					).native_karabiner_config[field] = replacement;
				});
			for (const field of Object.keys(karabinerSummary()))
				rejects((value) => {
					delete value.evidence.find((record) => record.scenario === 'karabiner_config')
						.native_karabiner_config[field];
				});
			rejects((value) => {
				delete value.evidence.find((record) => record.scenario === 'karabiner_config')
					.native_karabiner_config;
			});
			for (const [field, replacement] of [
				['complete', false],
				['checks', 0],
				['preference_restored', false],
				['nonce', ''],
				['pid', 0],
				['version', '0.0.0'],
				['runtime', 'stubbed Hammerspoon'],
				['executable', '/other/Hammerspoon']
			])
				rejects((value) => {
					value.evidence[0].native_delayed_timer[field] = replacement;
				});
			for (const field of Object.keys(timerSummary())) {
				rejects((value) => {
					delete value.evidence[0].native_delayed_timer[field];
				});
			}
			rejects((value) => {
				delete value.evidence[0].native_delayed_timer;
			});
			rejects((value) => {
				value.evidence[0].package_sha256 = 'c'.repeat(64);
			});
		}
	}
}

const timerEvidenceRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-timer-evidence-'));
try {
	const resultFile = path.join(timerEvidenceRoot, 'result.json');
	const archive = path.join(timerEvidenceRoot, 'archive.zip');
	const output = path.join(timerEvidenceRoot, 'evidence.json');
	fs.writeFileSync(archive, 'owned archive fixture');
	for (const summary of [undefined, {}, { ...timerSummary(), complete: false }]) {
		fs.writeFileSync(
			resultFile,
			JSON.stringify({
				scenario: 'clean',
				failures: [],
				native_delayed_timer: summary
			})
		);
		assert.throws(
			() => recordMac(resultFile, archive, output),
			'recording may not admit an incomplete native probe'
		);
		assert.equal(fs.existsSync(output), false, 'a refused record must publish no evidence');
	}
	fs.writeFileSync(
		resultFile,
		JSON.stringify({
			scenario: 'clean',
			failures: [],
			native_delayed_timer: timerSummary()
		})
	);
	recordMac(resultFile, archive, output);
	assert.deepEqual(
		JSON.parse(fs.readFileSync(output, 'utf8')).native_delayed_timer,
		timerSummary(),
		'the aggregate judge must retain the exact admitted native summary'
	);
} finally {
	fs.rmSync(timerEvidenceRoot, { recursive: true, force: true });
}

const karabinerEvidenceRoot = fs.mkdtempSync(
	path.join(os.tmpdir(), 'ergopti-native-karabiner-evidence-')
);
try {
	const resultFile = path.join(karabinerEvidenceRoot, 'result.json');
	const archive = path.join(karabinerEvidenceRoot, 'archive.zip');
	const output = path.join(karabinerEvidenceRoot, 'evidence.json');
	fs.writeFileSync(archive, 'owned archive fixture');
	for (const summary of [undefined, {}, { ...karabinerSummary(), lease_initialized: true }]) {
		fs.writeFileSync(
			resultFile,
			JSON.stringify({
				scenario: 'karabiner_config',
				failures: [],
				native_karabiner_config: summary
			})
		);
		assert.throws(
			() => recordMac(resultFile, archive, output),
			'native graph qualification must precede evidence publication'
		);
		assert.equal(
			fs.existsSync(output),
			false,
			'refused native graph evidence must never be published'
		);
	}
	fs.writeFileSync(
		resultFile,
		JSON.stringify({
			scenario: 'karabiner_config',
			failures: [],
			native_karabiner_config: karabinerSummary()
		})
	);
	recordMac(resultFile, archive, output);
	assert.deepEqual(
		JSON.parse(fs.readFileSync(output, 'utf8')).native_karabiner_config,
		karabinerSummary()
	);
} finally {
	fs.rmSync(karabinerEvidenceRoot, { recursive: true, force: true });
}

const startupEvidenceRoot = fs.mkdtempSync(
	path.join(os.tmpdir(), 'ergopti-native-startup-evidence-')
);
const savedGithubSha = process.env.GITHUB_SHA;
try {
	process.env.GITHUB_SHA = 'a'.repeat(40);
	const executable = path.join(startupEvidenceRoot, 'Ergoptia.exe');
	const bytes = 'owned packaged byte fixture';
	fs.writeFileSync(executable, bytes);
	const native = windowsStartup();
	native.executable = executable;
	native.receipt.executable = executable;
	native.launched_sha256 = crypto.createHash('sha256').update(bytes).digest('hex');
	const resultFile = path.join(startupEvidenceRoot, 'observation.json');
	const output = path.join(startupEvidenceRoot, 'evidence.json');
	const publishObservation = (observation) =>
		fs.writeFileSync(
			resultFile,
			JSON.stringify({
				marker_seen: true,
				crashed_early: false,
				marker_seconds: 1,
				native_startup: observation
			})
		);
	const foreignReceipt = structuredClone(native);
	foreignReceipt.receipt.executable = path.join(
		startupEvidenceRoot,
		'foreign sibling',
		'Ergoptia.exe'
	);
	publishObservation(foreignReceipt);
	assert.throws(
		() => recordWindows(resultFile, executable, output),
		/Readiness came from another executable/
	);
	assert.equal(
		fs.existsSync(output),
		false,
		'a foreign same-basename receipt must publish no evidence'
	);
	const foreignPath = structuredClone(native);
	foreignPath.executable = path.join(startupEvidenceRoot, 'another', 'Ergoptia.exe');
	foreignPath.receipt.executable = foreignPath.executable;
	publishObservation(foreignPath);
	assert.throws(() => recordWindows(resultFile, executable, output), /not the launched executable/);
	assert.equal(fs.existsSync(output), false, 'a path substitution must publish no evidence');
	publishObservation(native);
	fs.writeFileSync(executable, bytes + ' changed after launch');
	assert.throws(() => recordWindows(resultFile, executable, output), /Package bytes differ/);
	assert.equal(fs.existsSync(output), false, 'changed package bytes must publish no evidence');
	fs.writeFileSync(executable, bytes);
	recordWindows(resultFile, executable, output);
	assert.equal(
		JSON.parse(fs.readFileSync(output, 'utf8')).package_sha256,
		native.launched_sha256,
		'the successful record carries the exact launched bytes'
	);
} finally {
	if (savedGithubSha === undefined) delete process.env.GITHUB_SHA;
	else process.env.GITHUB_SHA = savedGithubSha;
	fs.rmSync(startupEvidenceRoot, { recursive: true, force: true });
}

/** Pin fresh feature runners and the exact independently gated additional suites. */
function checkCore(
	caller,
	body,
	prepare,
	browser,
	planner = displayPlan,
	integration = coreIntegration
) {
	assert.deepEqual(pipeline.needsOf(caller), ['validate', 'prepare-common']);
	assert.equal(pipeline.field(caller, 'if'), null);
	assert.equal(
		pipeline.field(caller, 'uses'),
		`./${repoPaths.rel('github.workflows')}/ci-common.yml`
	);
	assert.match(caller, /^      common_plan: \$\{\{ needs\.prepare-common\.outputs\.plan \}\}$/m);
	assert.deepEqual(pipeline.needsOf(body), []);
	assert.equal(pipeline.field(body, 'if'), null);
	assert.match(body, /^      fail-fast: false$/m);
	assert.equal(
		pipeline.field(body, 'strategy'),
		'fail-fast: false matrix: ${{ fromJSON(inputs.common_plan).matrix }}'
	);
	assert.deepEqual(pipeline.needsOf(prepare), []);
	assert.equal(pipeline.field(prepare, 'if'), null);
	assert.equal(pipeline.field(prepare, 'outputs'), 'plan: ${{ steps.plan.outputs.plan }}');
	assert.equal(
		pipeline.stepField(
			pipeline.step(prepare, 'Plan every canonical feature and additional suite'),
			'id'
		),
		'plan'
	);
	assert.deepEqual(
		pipeline.runOf(pipeline.step(prepare, 'Plan every canonical feature and additional suite')),
		['set -euo pipefail', `node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs plan`]
	);
	const inventory = loadInventory(path.resolve(__dirname, '../..'));
	for (const ref of ['refs/heads/main', 'refs/heads/dev']) {
		const planned = planner(inventory, ref);
		// The integration- features are the Integration lots; every other row a Unit lot.
		const integrationLots = Object.keys(planned.metadata).filter((lot) =>
			planned.metadata[lot].feature.startsWith('integration-')
		);
		assert.ok(integrationLots.length > 0, 'Common keeps an Integration column');
		assert.deepEqual(planned.integration_matrix, { lot: integrationLots });
		assert.deepEqual(planned.matrix, {
			lot: Object.keys(planned.metadata).filter((lot) => !integrationLots.includes(lot))
		});
		const rows = Object.values(planned.metadata);
		assert.deepEqual(rows, [
			...inventory.features.map((feature) => ({ suite: 'js', feature })),
			{ suite: 'properties', feature: 'properties' },
			{ suite: 'hotstrings-format', feature: 'hotstrings-format' },
			ref === 'refs/heads/main'
				? { suite: 'mutation', feature: 'mutation' }
				: { suite: 'mutation-rehearsal', feature: 'mutation-rehearsal' }
		]);
	}
	const steps = pipeline.steps(body);
	const checkout = steps.filter(
		(step) => pipeline.stepField(step.body, 'uses') === 'actions/checkout@v4'
	);
	assert.equal(checkout.length, 1);
	assert.equal(pipeline.stepField(checkout[0].body, 'with'), null);
	assert.doesNotMatch(body, /\bgit (?:fetch|pull|clone)\b/);
	assert.match(body, /^      COMMON_LOT: \$\{\{ matrix\.lot \}\}$/m);
	assert.match(body, /^      COMMON_PLAN: \$\{\{ inputs\.common_plan \}\}$/m);
	const admission = pipeline.step(body, 'Admit the complete Common lot map');
	assert.equal(pipeline.stepField(admission, 'id'), 'common-lot');
	assert.equal(pipeline.stepField(admission, 'if'), null);
	assert.equal(pipeline.stepField(admission, 'continue-on-error'), null);
	assert.deepEqual(pipeline.runOf(admission), [
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs select unit`
	]);
	assert.ok(
		body.indexOf(admission) <
			body.indexOf(pipeline.step(body, `Install native validation ${repoPaths.rel('tools')}`))
	);
	const hotstrings = pipeline.step(body, 'Check hotstring TOML files are sorted and formatted');
	assert.equal(pipeline.stepField(hotstrings, 'id'), 'hotstrings-format');
	assert.equal(
		pipeline.stepField(hotstrings, 'if'),
		"${{ !cancelled() && steps.common-lot.outputs.suite == 'hotstrings-format' }}"
	);
	assert.equal(pipeline.stepField(hotstrings, 'continue-on-error'), null);
	assert.deepEqual(pipeline.runOf(hotstrings), [
		`python ${repoPaths.rel('tools')}/format_toml.py --hotstrings --all --check`
	]);
	assert.ok(
		body.indexOf(hotstrings) < body.indexOf(pipeline.step(body, 'Run shared validation suite'))
	);
	assert.equal(
		pipeline.stepField(pipeline.step(body, 'Run shared validation suite'), 'env'),
		'SUITE: ${{ steps.common-lot.outputs.suite }} FEATURE: ${{ steps.common-lot.outputs.feature }} LOT_CHECKS: ${{ steps.common-lot.outputs.checks }}'
	);
	assert.deepEqual(pipeline.runOf(pipeline.step(body, 'Run shared validation suite')), [
		'set -euo pipefail',
		'case "$SUITE" in',
		'    js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;',
		'    properties) npm run test:properties ;;',
		'    mutation) npm run test:mutation ;;',
		'    mutation-rehearsal) npm run test:mutation-rehearsal ;;',
		"    left-out) echo 'No change since this lot was last green reaches its checks.' ;;",
		'    hotstrings-format) test "${{ steps.hotstrings-format.outcome }}" = success ;;',
		'    *) exit 1 ;;',
		'esac'
	]);
	assert.ok(steps.some((step) => pipeline.stepField(step.body, 'run') === 'npm ci'));
	assert.match(
		body,
		/sudo python3 "\$GITHUB_WORKSPACE\/tools\/ci\/runner\/ubuntu_apt\.py" -y lua5\.4 lua-luv libxml2-utils/
	);
	// Every stage starts with the lane; the verdict requires each of them.
	assert.deepEqual(pipeline.needsOf(integration), []);
	assert.equal(pipeline.field(integration, 'if'), null);
	assert.equal(
		pipeline.field(integration, 'strategy'),
		'fail-fast: false matrix: ${{ fromJSON(inputs.common_plan).integration_matrix }}'
	);
	assert.match(integration, /^      COMMON_LOT: \$\{\{ matrix\.lot \}\}$/m);
	assert.match(integration, /^      COMMON_PLAN: \$\{\{ inputs\.common_plan \}\}$/m);
	const integrationAdmission = pipeline.step(
		integration,
		'Admit the complete Common integration lot map'
	);
	assert.equal(pipeline.stepField(integrationAdmission, 'id'), 'common-lot');
	assert.equal(pipeline.stepField(integrationAdmission, 'if'), null);
	assert.deepEqual(pipeline.runOf(integrationAdmission), [
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs select integration`
	]);
	const integrationRun = pipeline.step(integration, 'Run shared integration suite');
	assert.equal(pipeline.stepField(integrationRun, 'if'), null);
	assert.equal(pipeline.stepField(integrationRun, 'continue-on-error'), null);
	assert.deepEqual(pipeline.runOf(integrationRun), [
		'set -euo pipefail',
		'case "$SUITE" in',
		'    js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;',
		"    left-out) echo 'No change since this lot was last green reaches its checks.' ;;",
		'    *) exit 1 ;;',
		'esac'
	]);
	for (const name of [
		'Retain shared integration timings, including interrupted runs',
		'Retain captured JS integration failure output'
	])
		assert.equal(pipeline.stepField(pipeline.step(integration, name), 'if'), 'always()');
	assert.deepEqual(pipeline.needsOf(browser), []);
	// The change impact plan may skip the site chain; the Common verdict admits
	// that skip only against the persisted plan (common-site-verdict.cjs).
	assert.equal(pipeline.field(browser, 'if'), 'inputs.site');
	for (const [name, command] of [
		[
			'Install shared UI browsers',
			`node ${repoPaths.rel('tools.ci')}/runner/install-playwright.cjs chromium webkit`
		],
		['Test shared hotstring editor rendering', 'npm run test:browser:hotstring-editor'],
		['Test shared Versions installation rendering', 'npm run test:browser:changelog-install'],
		['Test shared layout optimizer page', 'npm run test:browser:layout-optimizer']
	]) {
		const step = pipeline.step(browser, name);
		assert.equal(pipeline.stepField(step, 'if'), null);
		assert.equal(pipeline.stepField(step, 'run'), command);
		assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
	}
}

const coreCaller = pipeline.job('core');
const core = pipeline.job('shared-validation');
const corePrepare = pipeline.job('prepare-common');
const coreBrowser = pipeline.job('common-e2e');
const coreIntegration = pipeline.job('common-integration');
assert.equal(
	pipeline.locate('shared-validation').file,
	`${repoPaths.rel('github.workflows')}/ci-common.yml`
);
checkCore(coreCaller, core, corePrepare, coreBrowser);
for (const [from, to] of [
	['needs: [validate, prepare-common]', 'needs: [macos]'],
	[
		`./${repoPaths.rel('github.workflows')}/ci-common.yml`,
		`./${repoPaths.rel('github.workflows')}/foreign.yml`
	]
]) {
	const changed = coreCaller.replace(from, to);
	assert.notEqual(changed, coreCaller, from + ' must mutate the actual Common caller');
	assert.throws(() => checkCore(changed, core, corePrepare, coreBrowser), from);
}
for (const drop of ['mutation', 'mutation-rehearsal', 'properties', 'hotstrings-format']) {
	assert.throws(
		() =>
			checkCore(coreCaller, core, corePrepare, coreBrowser, (inventory, ref) => {
				const metadata = Object.fromEntries(
					Object.entries(displayPlan(inventory, ref).metadata).filter(
						([, row]) => row.suite !== drop
					)
				);
				return { matrix: { lot: Object.keys(metadata) }, metadata };
			}),
		'dropping the actual ' + drop + ' row'
	);
}
assert.throws(
	() =>
		checkCore(coreCaller, core, corePrepare, coreBrowser, (inventory) =>
			displayPlan(inventory, 'refs/heads/dev')
		),
	'main must retain its actual mutation row'
);
for (const [from, to] of [
	['fail-fast: false', 'fail-fast: true'],
	[
		'js) npm run test:js -- --feature "$FEATURE" ${LOT_CHECKS:+"--only=$LOT_CHECKS"} ;;',
		'js) npm run test:js -- --only lint ;;'
	],
	["name: 'Unit tests'", "name: 'Unit tests'\n    needs: [prepare-common]"],
	['FEATURE: ${{ steps.common-lot.outputs.feature }}', 'FEATURE: foreign'],
	['COMMON_LOT: ${{ matrix.lot }}', 'COMMON_LOT: foreign'],
	['COMMON_PLAN: ${{ inputs.common_plan }}', 'COMMON_PLAN: {}'],
	['id: common-lot', 'id: common-lot\n        if: false'],
	[
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs select`,
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs plan`
	],
	['id: hotstrings-format', 'id: foreign-format'],
	[
		`python ${repoPaths.rel('tools')}/format_toml.py --hotstrings --all --check`,
		`python ${repoPaths.rel('tools')}/format_toml.py --hotstrings --all`
	],
	[
		'hotstrings-format) test "${{ steps.hotstrings-format.outcome }}" = success ;;',
		'hotstrings-format) true ;;'
	],
	[
		'- uses: actions/checkout@v4',
		'- uses: actions/checkout@v4\n        with:\n          fetch-depth: 0'
	]
]) {
	const changed = core.replace(from, to);
	assert.notEqual(changed, core, from + ' must actually mutate the shared gate');
	assert.throws(() => checkCore(coreCaller, changed, corePrepare, coreBrowser), from);
}
for (const [from, to] of [
	['plan: ${{ steps.plan.outputs.plan }}', 'plan: ${{ steps.plan.outputs.matrix }}'],
	[
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs plan`,
		`node ${repoPaths.rel('tools.ci')}/scope/js-feature-matrix.cjs select`
	]
]) {
	const changed = corePrepare.replace(from, to);
	assert.notEqual(changed, corePrepare, 'one actual Common producer mutation');
	assert.throws(() => checkCore(coreCaller, core, changed, coreBrowser));
}
for (const [from, to] of [
	['run: npm run test:browser:hotstring-editor', 'run: echo skipped browser gate'],
	['run: npm run test:browser:changelog-install', 'run: echo skipped Versions browser gate'],
	[
		'run: npm run test:browser:changelog-install',
		'continue-on-error: true\n        run: npm run test:browser:changelog-install'
	],
	[
		`node ${repoPaths.rel('tools.ci')}/runner/install-playwright.cjs chromium webkit`,
		'npx playwright install chromium'
	],
	[
		'run: npm run test:browser:hotstring-editor',
		"if: matrix.suite == 'never'\n        run: npm run test:browser:hotstring-editor"
	]
]) {
	const changed = coreBrowser.replace(from, to);
	assert.notEqual(changed, coreBrowser, from + ' must actually mutate the browser gate');
	assert.throws(() => checkCore(coreCaller, core, corePrepare, changed), from);
}

for (const [job, platform] of [
	['macos-ok', 'macos'],
	['windows-ok', 'windows']
]) {
	assert.ok(
		pipeline
			.job(job)
			.includes(`node ${repoPaths.rel('tools.test')}/desktop-ci-evidence.cjs verify ${platform}`)
	);
}
/** Requires actual native Ollama inputs and receiving before Brew can fail. */
function checkManagedOllamaNative(body, buildBody) {
	const role = macRoleBody(body, 'managed-ollama-native', 40);
	// The clean source build runs in a cell of its own job, which the
	// receiving job needs: a matrix cell cannot need another cell.
	// The build itself is the shared build-managed-ollama action (which
	// prerelease-fast.yml runs too): one guarded call, then the seal, the
	// handoff and the evidence of this cell.
	const producer = macRoleBody(buildBody, 'managed-ollama-build', 4);
	assert.throws(() => Mac.selected(body, 'managed-ollama-build'), /Missing Mac role/);
	const call = pipeline.step(producer, 'Build the clean native source asset');
	assert.equal(
		pipeline.stepField(call, 'uses'),
		`./${repoPaths.rel('github')}/actions/build-managed-ollama`
	);
	assert.equal(pipeline.stepField(call, 'if'), Mac.condition('managed-ollama-build'));
	assert.equal(pipeline.stepField(call, 'id'), 'ollama-native-producer');
	assert.match(call, /^          architecture: \$\{\{ env\.MACOS_STAGE_ARCHITECTURE \}\}$/m);
	assert.match(call, /^          release: \$\{\{ inputs\.release && 'true' \|\| 'false' \}\}$/m);
	assert.match(call, /^          source_sha: \$\{\{ github\.sha \}\}$/m);
	for (const name of [
		'Admit the canonical native toolchain and public inputs for the clean build',
		'Acquire and verify genuine pinned upstream inputs',
		'Build and admit the actual native source asset'
	])
		assert.match(pipeline.step(buildBody, name), /^          GOTOOLCHAIN: 'local'$/m);
	for (const step of [
		...Mac.selected(body, 'managed-ollama-native'),
		...Mac.selected(buildBody, 'managed-ollama-build').filter((step) => step.body !== call)
	]) {
		assert.match(step.body, /^          GOTOOLCHAIN: 'local'$/m);
		assert.match(step.body, /^          ERGOPTI_RELEASE_TAG: '\$\{\{ inputs\.tag \}\}'$/m);
		assert.match(
			step.body,
			/^          ERGOPTI_RELEASE: "\$\{\{ inputs\.release && 'true' \|\| 'false' \}\}"$/m
		);
		assert.match(step.body, /^          ERGOPTI_RELEASE_VERSION: '\$\{\{ inputs\.version \}\}'$/m);
		assert.match(step.body, /^          ERGOPTI_RELEASE_CHANNEL: '\$\{\{ inputs\.channel \}\}'$/m);
		assert.match(
			step.body,
			/^          ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: '\$\{\{ env\.MACOS_STAGE_ARCHITECTURE \}\}'$/m
		);
	}
	const acquire = pipeline.step(buildBody, 'Acquire and verify genuine pinned upstream inputs');
	assert.equal(pipeline.stepField(acquire, 'if'), null);
	assert.match(
		acquire,
		/git -C "\$ERGOPTI_OLLAMA_SOURCE" fetch --depth=1 --no-tags origin "\$ERGOPTI_OLLAMA_SOURCE_COMMIT"/
	);
	assert.match(acquire, /actual == identity\['sha256'\]/);
	assert.match(acquire, /archive\.stat\(\)\.st_size == identity\['bytes'\]/);
	const build = pipeline.step(buildBody, 'Build and admit the actual native source asset');
	assert.equal(pipeline.stepField(build, 'if'), null);
	assert.ok(
		buildBody.indexOf(build) <
			buildBody.indexOf(
				pipeline.step(producer, 'Seal the clean native source build for its receiving cell')
			),
		'the build precedes its seal'
	);
	const seal = pipeline.step(producer, 'Seal the clean native source build for its receiving cell');
	assert.equal(
		pipeline.stepField(seal, 'if'),
		Mac.condition(
			'managed-ollama-build',
			"${{ !cancelled() && steps.ollama-native-producer.outcome == 'success' }}"
		)
	);
	assert.match(
		seal,
		new RegExp(
			String.raw`^          node ${repoPaths.expand('{tools.ci}')}/release/managed-ollama-handoff\.cjs seal "\$RUNNER_TEMP/managed-ollama-handoff"$`,
			'm'
		)
	);
	const hand = pipeline.step(producer, 'Hand the clean native source build to its receiving cell');
	assert.match(
		hand,
		/^          name: managed-ollama-build-\$\{\{ env\.MACOS_STAGE_ARCHITECTURE \}\}-\$\{\{ github\.sha \}\}-\$\{\{ github\.run_id \}\}-\$\{\{ github\.run_attempt \}\}$/m
	);
	assert.match(hand, /^          if-no-files-found: error$/m);
	assert.doesNotMatch(producer, /actions\/cache|GOCACHE|GOMODCACHE/);
	const admission = pipeline.step(
		role,
		'Receive and admit the clean native source asset from its build cell'
	);
	assert.equal(pipeline.stepField(admission, 'id'), 'ollama-native-build');
	assert.equal(
		pipeline.stepField(admission, 'if'),
		Mac.condition('managed-ollama-native', "${{ !cancelled() && matrix.scenario != 'xctest' }}")
	);
	assert.match(
		admission,
		new RegExp(
			String.raw`^          node ${repoPaths.expand('{tools.ci}')}/release/managed-ollama-handoff\.cjs receive "\$RUNNER_TEMP/managed-ollama-handoff"$`,
			'm'
		)
	);
	assert.match(admission, /^          GITHUB_TOKEN: \$\{\{ github\.token \}\}$/m);
	assert.doesNotMatch(role, /tools\/build\/macos\/managed-ollama\/build-macos-managed-ollama\.py/);
	for (const command of [
		`${repoPaths.rel('tools.build')}/macos/managed-ollama/build-macos-managed-ollama.py`,
		`${repoPaths.rel('tools.test')}/macos_managed_ollama_catalogue_test.py --native`,
		`${repoPaths.rel('tools.build')}/macos/managed-ollama/stage-macos-managed-ollama-catalogue.py`
	])
		assert.ok(build.includes(command));
	assert.match(build, /--release "\$ERGOPTI_RELEASE" --release-tag "\$ERGOPTI_RELEASE_TAG"/);
	const listener = pipeline.step(
		role,
		'Qualify actual SDK accepted-owner and deadline XCTest controls'
	);
	assert.match(
		listener,
		/--filter 'ManagedOllamaAPIWorkerTests\|ManagedPTYWorkerTests\|ManagedImageAliasTests\|OwnedSuspendedImageTests\|ManagedListenerPathIdentityTests\|ManagedNetworkBootstrapTests'/
	);
	const census = xctestCensus(SDK_XCTEST_CLASSES);
	receiveSdkCensus(listener, census);
	// The census pinned before the PTY guardian and CA-drop cases were added
	// (11, 6 and 49) must be refused, or a stale count reaches macOS CI again.
	assert.throws(() =>
		receiveSdkCensus(
			listener.replace(
				`Executed ${census.ManagedPTYWorkerTests} tests,`,
				`Executed ${census.ManagedPTYWorkerTests - 2} tests,`
			),
			census
		)
	);
	assert.throws(() => receiveSdkCensus(listener, { ...census, ManagedNetworkBootstrapTests: 6 }));
	assert.equal(pipeline.stepField(listener, 'continue-on-error'), null);
	assert.equal(
		pipeline.stepField(listener, 'if'),
		Mac.condition('managed-ollama-native', "${{ matrix.scenario != 'runtime' }}")
	);
	const receive = pipeline.step(
		role,
		'Receive actual native model create, pull, inference and retirement'
	);
	assert.match(receive, /for profile in pac-inline pac-url explicit-proxy/);
	assert.match(receive, /tools\/diagnostics\/macos\/ollama\/macos_managed_ollama_receiving\.py/);
	assert.match(
		receive,
		/--archive "\$ERGOPTI_OLLAMA_ASSET" --catalogue "\$ERGOPTI_OLLAMA_CATALOGUE"/
	);
	assert.equal(pipeline.stepField(receive, 'continue-on-error'), null);
	assert.equal(
		pipeline.stepField(receive, 'if'),
		Mac.condition(
			'managed-ollama-native',
			"${{ !cancelled() && steps.ollama-native-build.outcome == 'success' && matrix.scenario != 'xctest' }}"
		)
	);
	assert.doesNotMatch(role, /gh release|softprops\/action-gh-release|createRelease|--cross/);
}
const managedOllamaNative = pipeline.job(Mac.stage['managed-ollama-native']);
const managedOllamaBuild = pipeline.job(Mac.stage['managed-ollama-build']);
checkManagedOllamaNative(managedOllamaNative, managedOllamaBuild);
assert.deepEqual(pipeline.needsOf(pipeline.job('macos-ok')), ['launch']);
assert.match(
	pipeline.step(pipeline.job('macos-ok'), 'Require the complete source-bound stage chain'),
	new RegExp(
		String.raw`node ${repoPaths.expand('{tools.ci}')}/verdicts/macos-stage-roles\.cjs verdict`
	)
);
assert.ok(pipeline.job('macos').includes('tag: ${{ needs.validate.outputs.tag }}'));
for (const [from, to] of [
	['    needs:\n      - integration-hs\n', ''],
	['    needs:\n      - integration-hs', 'needs: []'],
	[
		'matrix: ${{ fromJSON(needs.integration-hs.outputs.e2e_matrix) }}',
		'matrix: ${{ fromJSON(needs.integration-hs.outputs.foreign_matrix) }}'
	],
	['    needs:\n      - integration-hs', 'needs: [e2e-hs]'],
	['    needs:\n      - integration-hs', 'needs: [e2e-hs, test-linux]'],
	['    needs:\n      - integration-hs', 'needs: [package-macos]'],
	[
		'runs-on: ${{ fromJSON(needs.integration-hs.outputs.e2e_metadata)[matrix.lot].runner }}',
		'runs-on: ubuntu-latest'
	],
	['fail-fast: false', 'fail-fast: true'],
	[
		'MACOS_STAGE_METADATA: ${{ needs.integration-hs.outputs.e2e_metadata }}',
		'MACOS_STAGE_METADATA: ${{ needs.integration-hs.outputs.e2e_matrix }}'
	],
	['[matrix.lot].role', '[matrix.lot].runner'],
	['Record actual stage role outcome — ${{ matrix.lot }}', 'Record actual stage role outcome'],
	[
		"ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: '${{ env.MACOS_STAGE_ARCHITECTURE }}'",
		"ERGOPTI_OLLAMA_EXPECTED_ARCHITECTURE: '${{ env.MACOS_STAGE_RUNNER }}'"
	],
	["env.MACOS_STAGE_ROLE == 'managed-ollama-native'", "env.MACOS_STAGE_ROLE == 'tooltip-canvas'"],
	["GOTOOLCHAIN: 'local'", "GOTOOLCHAIN: 'auto'"],
	['fetch --depth=1 --no-tags origin', 'fetch --depth=1 --no-tags other'],
	["actual == identity['sha256']", 'actual == actual'],
	['macos_managed_ollama_catalogue_test.py --native', 'macos_managed_ollama_catalogue_test.py'],
	['for profile in pac-inline pac-url explicit-proxy', 'for profile in pac-inline'],
	['managed-ollama-handoff.cjs receive', 'managed-ollama-handoff.cjs seal'],
	['managed-ollama-handoff.cjs seal', 'true managed-ollama-handoff.cjs seal'],
	[
		"env.MACOS_STAGE_ROLE == 'managed-ollama-build'",
		"env.MACOS_STAGE_ROLE == 'managed-ollama-native'"
	],
	['id: ollama-native-producer', 'id: ollama-native-build'],
	[
		'managed-ollama-build-${{ env.MACOS_STAGE_ARCHITECTURE }}-${{ github.sha }}',
		'managed-ollama-build-${{ env.MACOS_STAGE_ARCHITECTURE }}-latest'
	],
	['Executed 12 tests, with 0 failures', 'Executed 0 tests, with 0 failures'],
	['    name: E2E tests', '    needs: package-macos\n    name: E2E tests'],
	['    name: E2E tests', '    if: inputs.release\n    name: E2E tests'],
	['    name: E2E tests', '    continue-on-error: true\n    name: E2E tests']
]) {
	// Each mutation is refused in every job that holds its text.
	let mutated = 0;
	for (const [native, build] of [
		[managedOllamaNative.replace(from, to), managedOllamaBuild],
		[managedOllamaNative, managedOllamaBuild.replace(from, to)]
	]) {
		if (native === managedOllamaNative && build === managedOllamaBuild) continue;
		mutated++;
		assert.throws(() => checkManagedOllamaNative(native, build), from);
	}
	assert.ok(mutated > 0, from);
}

for (const [job, name] of [
	['launch', 'Retain launch evidence'],
	['launch-windows', 'Upload mandatory launch evidence']
]) {
	const upload = pipeline.step(pipeline.job(job), name);
	assert.match(upload, /overwrite: true/);
	assert.doesNotMatch(upload, /github\.run_attempt/);
}
const launch = pipeline.job('launch-windows');
/** Requires native refusal probes to run on a Windows unit row, long before package admission. */
function checkWindowsAdmission(body) {
	const admission = pipeline.step(body, 'Test native compiled startup admission');
	assert.equal(
		pipeline.stepField(admission, 'run'),
		`node ${repoPaths.rel('tools.test')}/test-desktop-ci-evidence.cjs`
	);
	assert.equal(pipeline.stepField(admission, 'shell'), 'pwsh');
	assert.equal(pipeline.stepField(admission, 'if'), "matrix.module == 'meta'");
	assert.equal(pipeline.stepField(admission, 'continue-on-error'), null);
	// Locked dependencies are installed by the unit row itself, before this step.
	assert.ok(body.indexOf('- run: npm ci') < body.indexOf(admission));
	assert.ok(
		body.indexOf(admission) < body.indexOf('name: Run AHK test suite'),
		'the startup admission runs before the AHK suite of its row'
	);
}
checkWindowsAdmission(pipeline.job('test-ahk'));
assert.equal(
	pipeline.steps(launch).filter((step) => step.name === 'Test native compiled startup admission')
		.length,
	0,
	'the compiled-package job no longer owns the startup admission'
);

/** The actual downloaded candidate must pass both genuine installed launches. */
function checkCompiledUpgradeGate(body) {
	const name = 'Qualify compiled prior-release upgrade and installed full save';
	const step = pipeline.step(body, name);
	assert.equal(pipeline.stepField(step, 'shell'), 'pwsh');
	assert.equal(pipeline.stepField(step, 'if'), null);
	assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
	assert.equal(pipeline.stepField(step, 'timeout-minutes'), '10');
	const run = pipeline.runOf(step).join('\n');
	assert.match(run, /\.\/tools\/test\/run-compiled-save-upgrade\.ps1/);
	assert.match(
		run,
		/-Executable "\$env:RUNNER_TEMP\/package\/apps\/ergoptia\/src\/windows\/Ergoptia\.exe"/
	);
	assert.match(run, /-StartupEvidence "\$env:RUNNER_TEMP\/evidence\.json"/);
	assert.ok(body.indexOf('name: Smoke test compiled Ergoptia.exe') < body.indexOf(step));
	assert.ok(
		body.indexOf(step) <
			body.indexOf('name: Qualify programmable hotstrings in the actual compiled package')
	);
	const dependencies = pipeline.step(body, 'Install locked native acceptance dependencies');
	assert.equal(pipeline.stepField(dependencies, 'run'), 'npm ci --ignore-scripts');
	assert.equal(pipeline.stepField(dependencies, 'if'), null);
}
checkCompiledUpgradeGate(launch);
for (const [from, to] of [
	[
		'name: Qualify compiled prior-release upgrade and installed full save',
		'name: Absent installed acceptance'
	],
	['run-compiled-save-upgrade.ps1', 'run-compiled-user-hotstrings.ps1'],
	[
		'-StartupEvidence "$env:RUNNER_TEMP/evidence.json"',
		'-StartupEvidence "$env:RUNNER_TEMP/foreign.json"'
	],
	[
		`timeout-minutes: 10\n        run: |\n          ./${repoPaths.rel('tools.test')}/run-compiled-save-upgrade.ps1`,
		`timeout-minutes: 10\n        continue-on-error: true\n        run: |\n          ./${repoPaths.rel('tools.test')}/run-compiled-save-upgrade.ps1`
	],
	[
		'name: Qualify compiled prior-release upgrade and installed full save\n        shell: pwsh',
		'name: Qualify compiled prior-release upgrade and installed full save\n        if: false\n        shell: pwsh'
	],
	['run: npm ci --ignore-scripts', 'run: echo no locked dependencies']
]) {
	const changed = launch.replace(from, to);
	assert.notEqual(changed, launch, 'the mutation must alter actual installed qualification');
	assert.throws(() => checkCompiledUpgradeGate(changed));
}

/**
 * A fresh-clone boot is a native Windows integration gate owned by exactly one
 * lot of the Integration matrix, never disabled.
 */
function checkFreshSourceBoot(body) {
	const step = pipeline.step(body, 'Test fresh Git clone bootstrap and warm startup');
	assert.equal(pipeline.stepField(step, 'shell'), 'pwsh');
	assert.equal(pipeline.stepField(step, 'if'), "matrix.lot == 'Fresh clone bootstrap'");
	assert.match(
		body,
		/^ {8}lot: \[[^\]\n]*\bFresh clone bootstrap\b[^\]\n]*\]$/m,
		'the owning lot must stay in the Integration matrix'
	);
	assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
	const run = pipeline.runOf(step).join('\n');
	assert.match(run, /\$env:ERGOPTI_AHK_EXE = \$ahk/);
	assert.match(
		run,
		new RegExp(
			String.raw`node ${repoPaths.expand('{tools.test}')}/test-ahk-fresh-clone-startup\.cjs`
		)
	);
	assert.match(run, /if \(\$LASTEXITCODE -ne 0\) \{ exit \$LASTEXITCODE \}/);
}
const sourceBoot = pipeline.job('test-ahk');
const integrationBoot = pipeline.job('integration-ahk');
checkFreshSourceBoot(integrationBoot);

// pwsh keeps only the last native exit status: an unchecked first test died
// with a green step, and hid that the AutoHotkey variable had the wrong name.
{
	const step = pipeline.step(
		integrationBoot,
		'Run the proxy relay end to end through the fake network'
	);
	const lines = pipeline.runOf(step);
	const tests = lines.flatMap((line, index) => (/^\s*node /.test(line) ? [index] : []));
	assert.equal(tests.length, 3, 'the relay, override and Perplexity tests all run');
	for (const index of tests)
		assert.match(lines[index + 1], /if \(\$LASTEXITCODE -ne 0\) \{ exit \$LASTEXITCODE \}/);
	const overrideSource = fs.readFileSync(
		path.join(__dirname, 'test-windows-proxy-override-e2e.cjs'),
		'utf8'
	);
	assert.match(overrideSource, /process\.env\.ERGOPTI_AHK_EXE/, 'the name the step exports');
}
assert.ok(
	!pipeline.steps(sourceBoot).some((step) => step.name.includes('fresh Git clone')),
	'the fresh-clone boot runs once, in the Integration stage'
);

/** Requires bounded refusal facts without changing source admission authority. */
function checkSourceOwnerEvidence(source) {
	const body = source.match(/^function Get-SourceOwnerEvidence \{([\s\S]*?)^\}/m)?.[1];
	assert.ok(body, 'the actual native source-owner evidence producer must exist');
	const record = body.match(/return \[ordered\]@\{([\s\S]*?)\n {4}\}/)?.[1];
	assert.ok(record, 'the native evidence must have one closed record');
	assert.deepEqual(
		[...record.matchAll(/^ {8}([a-z_]+) =/gm)].map((match) => match[1]),
		[
			'schema_version',
			'native_present',
			'image_present',
			'image_exact',
			'command_present',
			'script_argument_exact'
		],
		'no process command, pathname or unrelated identity belongs in refusal evidence'
	);
	for (const predicate of [
		'schema_version = 1',
		'native_present = [bool]$nativePresent',
		'image_present = [bool]$imagePresent',
		'image_exact = [bool]($imagePresent -and $Native.ExecutablePath -ieq $Interpreter)',
		'command_present = [bool]$commandPresent',
		'script_argument_exact = [bool]($commandPresent -and\n' +
			'            [SourceBootProcess]::HasExactEntry($Native.CommandLine, $Entry))'
	])
		assert.ok(record.includes(predicate), 'the actual predicate must produce ' + predicate);
	assert.doesNotMatch(body, /OpenProcess|TerminateProcess|Get-AdmittedSourceHandle/);
	const refusal = source.match(
		/if \(\$null -eq \$native -or \$native\.ExecutablePath -ine \$Ahk -or\n {8}!\[SourceBootProcess\]::HasExactEntry\(\$native\.CommandLine, \$Entry\)\) \{([\s\S]*?)\n {4}\}/
	)?.[1];
	assert.ok(refusal, 'exact CIM image and first-script-argument admission must remain unchanged');
	assert.match(
		refusal,
		/Get-SourceOwnerEvidence -Native \$native -Interpreter \$Ahk -Entry \$Entry/
	);
	assert.match(refusal, /throw \('[^']*source-owner-evidence=' \+/);
	assert.match(refusal, /\$ownerEvidence \| ConvertTo-Json -Compress/);
}
const sourceObserver = fs.readFileSync(
	path.join(__dirname, 'fixtures/observe_ahk_source_boot.ps1'),
	'utf8'
);
/** Requires native path normalization before any source process starts. */
function checkCanonicalSourceEntry(source) {
	const canonical = source.match(
		/public static string CanonicalEntry\(string entry\) \{([\s\S]*?)^    \}/m
	)?.[1];
	assert.ok(canonical, 'the existing-file native canonical constructor must exist');
	for (const required of [
		'!Path.IsPathFullyQualified(entry) || !File.Exists(entry)',
		'string full = Path.GetFullPath(entry);',
		'GetLongPathName(full, canonical, (uint)canonical.Capacity)',
		'size == 0 || size >= canonical.Capacity || !File.Exists(canonical.ToString())',
		'return canonical.ToString();'
	])
		assert.ok(
			canonical.includes(required),
			'native canonical construction must retain ' + required
		);
	const normalize = '$Entry = [SourceBootProcess]::CanonicalEntry($Entry)';
	assert.equal(source.split(normalize).length - 1, 1, 'normalize the selected entry exactly once');
	assert.ok(source.indexOf('if ($LibraryOnly) { return }') < source.indexOf(normalize));
	assert.ok(source.indexOf(normalize) < source.indexOf('$initial = Start-Process'));
	assert.ok(source.includes('entry = $requestedEntry;'), 'observations preserve caller spelling');
	assert.ok(
		source.includes('[SourceBootProcess]::HasExactEntry($native.CommandLine, $requestedEntry)')
	);
	assert.ok(source.includes('[SourceBootProcess]::HasExactEntry($native.CommandLine, $Entry)'));
	assert.doesNotMatch(canonical, /GetFileInformationByHandle|Contains|EndsWith|GetFileName/);
}
checkCanonicalSourceEntry(sourceObserver);
for (const [from, to] of [
	['$Entry = [SourceBootProcess]::CanonicalEntry($Entry)', '$Entry = $Entry'],
	[
		'GetLongPathName(full, canonical, (uint)canonical.Capacity)',
		'GetLongPathName(entry, canonical, (uint)canonical.Capacity)'
	],
	['!Path.IsPathFullyQualified(entry) || !File.Exists(entry)', '!Path.IsPathFullyQualified(entry)'],
	['entry = $requestedEntry;', 'entry = $Entry;']
]) {
	assert.ok(
		sourceObserver.includes(from),
		'native normalization mutation must modify actual source'
	);
	assert.throws(() => checkCanonicalSourceEntry(sourceObserver.replaceAll(from, to)), from);
}
checkSourceOwnerEvidence(sourceObserver);
for (const [from, to] of [
	['function Get-SourceOwnerEvidence {', 'function MissingEvidenceProducer {'],
	['native_present = [bool]$nativePresent', 'raw_command = $Native.CommandLine'],
	[
		'image_exact = [bool]($imagePresent -and $Native.ExecutablePath -ieq $Interpreter)',
		'image_exact = [bool]$nativePresent'
	],
	[
		'[SourceBootProcess]::HasExactEntry($Native.CommandLine, $Entry))',
		'[SourceBootProcess]::HasExactEntry($Native.CommandLine, $Interpreter))'
	],
	['($ownerEvidence | ConvertTo-Json -Compress)', '($native | ConvertTo-Json -Compress)']
]) {
	assert.ok(
		sourceObserver.includes(from),
		'the source-owner mutation must modify an actual producer'
	);
	assert.throws(() => checkSourceOwnerEvidence(sourceObserver.replaceAll(from, to)), from);
}
/** Requires every isolated LLM runner, including deferred pointer dismissal, to gate CI. */
function checkIsolatedLlmSuites(body) {
	const step = pipeline.step(body, 'Run isolated AHK LLM suites');
	assert.equal(pipeline.stepField(step, 'shell'), 'pwsh');
	assert.equal(pipeline.stepField(step, 'if'), null);
	assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
	const lines = pipeline.runOf(step);
	const block = pipeline.scriptBlock(lines, 'foreach ($name in @(');
	assert.match(block[0], /^foreach /, 'the suite loop must execute outside conditional wrappers');
	const names = [...block[0].matchAll(/"(run_[a-z_]+\.ahk)"/g)].map((match) => match[1]);
	assert.equal(new Set(names).size, names.length, 'each isolated suite runs once');
	for (const name of ['run_llm_model_browser.ahk', 'run_llm_pointer_dismiss.ahk'])
		assert.ok(names.includes(name), name + ' must be a mandatory native suite');
	const nativeBody = block.filter((line) => !line.trimStart().startsWith('#')).join('\n');
	assert.doesNotMatch(
		nativeBody,
		/\b(?:continue|break|return)\b/,
		'selected suites cannot be skipped'
	);
	assert.match(nativeBody, /\$runner = Join-Path \$tests \$name/);
	assert.match(
		nativeBody,
		/\$proc = Start-Process -FilePath \$ahk -ArgumentList @\("\/ErrorStdOut", \$runner\)/
	);
	assert.match(nativeBody, /-Wait -PassThru/);
	assert.match(nativeBody, /if \(\$proc\.ExitCode -ne 0\) \{ \$failed \+= 1 \}/);
	assert.match(nativeBody, /validate-ahk-suite-manifest\.cjs/);
	assert.match(nativeBody, /--input \$env:ERGOPTI_AHK_RESULTS_FILE --json \$manifestFile/);
	assert.match(nativeBody, /if \(\$LASTEXITCODE -ne 0\) \{ \$failed \+= 1 \}/);
	assert.ok(pipeline.blockExits(pipeline.scriptBlock(lines, 'if ($failed -gt 0) {'), '1'));
}
checkIsolatedLlmSuites(sourceBoot);
for (const [from, to] of [
	[', "run_llm_pointer_dismiss.ahk"', ''],
	['- name: Run isolated AHK LLM suites', '- name: Run isolated AHK LLM suites\n        if: false'],
	[
		'- name: Run isolated AHK LLM suites',
		'- name: Run isolated AHK LLM suites\n        continue-on-error: true'
	],
	['$runner = Join-Path $tests $name', '$runner = Join-Path $tests "run_llm_model_browser.ahk"'],
	[
		'$runner = Join-Path $tests $name',
		'if ($name -eq "run_llm_pointer_dismiss.ahk") { continue }\n              $runner = Join-Path $tests $name'
	],
	['$proc = Start-Process -FilePath $ahk', '$proc = Write-Output -FilePath $ahk'],
	['if ($proc.ExitCode -ne 0) { $failed += 1 }', 'if ($proc.ExitCode -ne 0) { $failed += 0 }'],
	[
		'--input $env:ERGOPTI_AHK_RESULTS_FILE --json $manifestFile',
		'--input $env:UNUSED_RESULTS_FILE --json $manifestFile'
	],
	['if ($LASTEXITCODE -ne 0) { $failed += 1 }', 'if ($LASTEXITCODE -ne 0) { $failed += 0 }'],
	[
		'if ($failed -gt 0) { Write-Error "$failed isolated LLM suite(s) failed."; exit 1 }',
		'if ($failed -gt 0) { Write-Error "$failed isolated LLM suite(s) failed."; exit 0 }'
	]
]) {
	const originalStep = pipeline.step(sourceBoot, 'Run isolated AHK LLM suites');
	const mutatedStep = originalStep.replace(from, to);
	assert.notEqual(
		mutatedStep,
		originalStep,
		'the isolated-suite mutant must change its real subject'
	);
	const mutated = sourceBoot.replace(originalStep, mutatedStep);
	assert.throws(() => checkIsolatedLlmSuites(mutated), from);
}

for (const [from, to] of [
	[
		`node ${repoPaths.rel('tools.test')}/test-ahk-fresh-clone-startup.cjs`,
		'echo skipped source boot'
	],
	['$env:ERGOPTI_AHK_EXE = $ahk', '$env:UNUSED_AHK_EXE = $ahk'],
	["if: matrix.lot == 'Fresh clone bootstrap'", 'if: false'],
	["if: matrix.lot == 'Fresh clone bootstrap'", "if: matrix.lot == 'Nonexistent'"],
	[', Fresh clone bootstrap,', ', Nonexistent,'],
	[
		'- name: Test fresh Git clone bootstrap and warm startup',
		'- name: Test fresh Git clone bootstrap and warm startup\n        continue-on-error: true'
	]
])
	assert.throws(() => checkFreshSourceBoot(integrationBoot.replaceAll(from, to)), from);
for (const replacement of [
	'run: echo skipped native probes',
	`if: false\n        run: node ${repoPaths.rel('tools.test')}/test-desktop-ci-evidence.cjs`,
	`continue-on-error: true\n        run: node ${repoPaths.rel('tools.test')}/test-desktop-ci-evidence.cjs`
])
	assert.throws(() =>
		checkWindowsAdmission(
			launch.replace(
				`run: node ${repoPaths.rel('tools.test')}/test-desktop-ci-evidence.cjs`,
				replacement
			)
		)
	);
assert.match(launch, /name: assets-windows/);
assert.match(launch, /\$env:RUNNER_TEMP\\package\\apps\\ergoptia\\src\\windows\\Ergoptia\.exe/);
assert.doesNotMatch(launch, /build_static_bundle|Ahk2Exe/);
const profile = "${{ inputs.release && 'release' || 'ci' }}";
assert.ok(
	pipeline
		.step(pipeline.job('launch'), 'Retain launch evidence')
		.includes(`name: launch-gate-${profile}-`)
);
assert.ok(pipeline.job('macos-ok').includes(`pattern: launch-gate-${profile}-*`));
console.log(
	'[OK] Desktop verdicts reject incomplete launches; shared core gates run independently.'
);

/** Requires the actual zero-status assertion, excluding quoted and commented decoys. */
function checkNativeIdentityStatusAssertion(runtime) {
	const code = runtime.replace(
		/\/\/[^\r\n]*|\/\*[\s\S]*?\*\/|\/(?![/*])(?:\\[^\r\n]|\[(?:\\[^\r\n]|[^\]\\])*\]|[^/[\\\r\n])+\/[dgimsuvy]*|'(?:\\[\s\S]|[^'\\])*'|"(?:\\[\s\S]|[^"\\])*"|`(?:\\[\s\S]|[^`\\])*`/g,
		(literal) => literal.replace(/[^\r\n]/g, ' ')
	);
	assert.match(
		code,
		/^[\t ]*assert\s*\.\s*equal\s*\(\s*identity\s*\.\s*status\s*,\s*0\s*[,)]/m,
		'the native own-image status must be asserted equal to integer zero'
	);
}

for (const actual of [
	"assert.equal(identity.status, 0, 'native own-image status');",
	"assert.equal(\n\tidentity.status,\n\t0,\n\t'native own-image status'\n);"
])
	checkNativeIdentityStatusAssertion(actual);

// An incomplete regex must not stall the guard before the next assertion.
require('node:vm').runInNewContext(
	`(${checkNativeIdentityStatusAssertion.toString()})(input)`,
	{ assert, input: '/' + '[]'.repeat(256) + '\nassert.equal(identity.status, 0);' },
	{ timeout: HANG_BOUND_MS }
);
for (const decoy of [
	'assert.equal(result.status, 0);',
	'assert.equal(identity.status, 1);',
	'assert.equal(identity.status, 0.5);',
	"assert.equal(identity.status, '0');",
	'assert.ok(identity.status === 0);',
	'assert.notEqual(identity.status, 0);',
	'other.assert.equal(identity.status, 0);',
	'// assert.equal(identity.status, 0);',
	'/*\nassert.equal(identity.status, 0);\n*/',
	"const text = 'assert.equal(identity.status, 0);';",
	'const text = `\nassert.equal(identity.status, 0);\n`;'
])
	assert.throws(() => checkNativeIdentityStatusAssertion(decoy), decoy);

/** The native fixture must report its own canonical image without relaxing admission. */
function checkCompiledFixtureNormalization(source, runtime) {
	checkNativeIdentityStatusAssertion(runtime);
	for (const token of [
		'if (args.Length != 0 && args[0].StartsWith("--", StringComparison.Ordinal))',
		'CanonicalExistingFile(Process.GetCurrentProcess().MainModule.FileName)',
		'{ "executable", OwnExecutable() }',
		'!Path.IsPathRooted(path)',
		'Path.GetPathRoot(path).Length < 3',
		'piece == "." || piece == ".."',
		'!String.Equals(Path.GetFullPath(path), canonical, StringComparison.OrdinalIgnoreCase)',
		'!SamePhysicalFile(path, canonical)',
		'!File.Exists(path) || Directory.Exists(path)',
		'GetLongPathNameW(path, result, (uint)result.Capacity)',
		'size == 0 || size >= result.Capacity || size != result.Length',
		'!File.Exists(canonical) || Directory.Exists(canonical)',
		'SamePhysicalFile(alias, expected)',
		'shortSize > 0 && shortSize < shortBuffer.Capacity && shortSize == shortBuffer.Length',
		'var launchPath = forceNoShortAlias ? expected : alias;',
		'var aliasObserved = !String.Equals(launchPath, expected, StringComparison.OrdinalIgnoreCase);',
		'new ProcessStartInfo(launchPath, "--own-image")',
		'SamePhysicalFile(invalid, expected)',
		'Environment.CurrentDirectory = priorDirectory;',
		'new string[] { driveRelative, rootRelative, dotted, parentDotted }',
		'An existing malformed native module spelling was admitted.',
		'!SamePhysicalFile(expected, foreign)',
		'GetFileInformationByHandle(first, out a)',
		'GetFileInformationByHandle(second, out b)',
		'a.Volume == b.Volume && a.IndexHigh == b.IndexHigh && a.IndexLow == b.IndexLow',
		'SamePhysicalFile(module, canonical)',
		'(bool)receipt["same_file"] && (bool)receipt["alias_observed"] == aliasObserved',
		'String.Equals((string)receipt["canonical"], expected, StringComparison.OrdinalIgnoreCase)',
		'using (var child = Process.Start(start)) {\n            try {\n                var handle = child.Handle;',
		'if (!child.HasExited)',
		'child.Kill();',
		'child.WaitForExit(5000)',
		'receipt["executable"] = CanonicalExistingFile(foreign);'
	])
		assert.ok(source.includes(token), 'the native own-image contract must retain ' + token);
	assert.doesNotMatch(
		source,
		/IsPathFullyQualified|GetEnvironmentVariable\("(?:EXPECTED|ERGOPTI_EXPECTED)/
	);
	assert.doesNotMatch(
		source,
		/Path\.GetFullPath\(path\), path,/,
		'Framework alias expansion cannot be refused before native canonical admission'
	);
	for (const scenario of [
		'ready',
		'marker-only',
		'early-exit',
		'receipt-then-error-exit',
		'missing-logs',
		'logged-error',
		'foreign-nonce',
		'foreign-executable'
	])
		assert.ok(runtime.includes("'" + scenario + "'"), 'native admission must execute ' + scenario);
	for (const token of [
		'script.includes(\'-ArgumentList "/ErrorStdOut"\')',
		' --identity-controls ',
		' --identity-controls-no-short-alias ',
		'assert.equal(noShortAlias.status, 0',
		"assert.equal(noShortAlias.stderr, ''",
		"assert.equal(noShortAlias.stdout.trim(), identityMessage + 'unavailable (forced control).')",
		' --unknown; exit $LASTEXITCODE',
		"assert.equal(identity.stderr, ''",
		'assert.notEqual(unknownMode.status, 0',
		'assert.notEqual(result.status, 0',
		'failure.failures.length > 0',
		'assert.equal(result.status, 0',
		'receipt.compiled, true',
		'native_startup.exit_code, 0'
	])
		assert.ok(
			runtime.includes(token),
			'native compilation/admission controls must retain ' + token
		);
}
const compiledFixture = fs.readFileSync(
	path.join(__dirname, 'fixtures/windows_launch_child.cs'),
	'utf8'
);
const compiledRuntime = fs.readFileSync(
	path.join(__dirname, 'support/windows-launch-runtime.cjs'),
	'utf8'
);
checkCompiledFixtureNormalization(compiledFixture, compiledRuntime);
for (const [from, to] of [
	[
		'if (args.Length != 0 && args[0].StartsWith("--", StringComparison.Ordinal))',
		'if (args.Length != 0)'
	],
	[
		'CanonicalExistingFile(Process.GetCurrentProcess().MainModule.FileName)',
		'Process.GetCurrentProcess().MainModule.FileName'
	],
	['!Path.IsPathRooted(path)', 'false'],
	['Path.GetPathRoot(path).Length < 3', 'false'],
	['piece == "." || piece == ".."', 'false'],
	[
		'!String.Equals(Path.GetFullPath(path), canonical, StringComparison.OrdinalIgnoreCase)',
		'false'
	],
	['!SamePhysicalFile(path, canonical)', 'false'],
	['SamePhysicalFile(invalid, expected)', 'true'],
	['Environment.CurrentDirectory = priorDirectory;', '// restoration omitted'],
	['size == 0 || size >= result.Capacity || size != result.Length', 'size == 0'],
	['SamePhysicalFile(alias, expected)', 'true'],
	['shortSize > 0 && shortSize < shortBuffer.Capacity && shortSize == shortBuffer.Length', 'true'],
	['var launchPath = forceNoShortAlias ? expected : alias;', 'var launchPath = alias;'],
	[
		'var aliasObserved = !String.Equals(launchPath, expected, StringComparison.OrdinalIgnoreCase);',
		'var aliasObserved = true;'
	],
	['new ProcessStartInfo(launchPath, "--own-image")', 'new ProcessStartInfo(expected, "--unused")'],
	['!SamePhysicalFile(expected, foreign)', 'true'],
	[
		'(bool)receipt["same_file"] && (bool)receipt["alias_observed"] == aliasObserved',
		'(bool)receipt["same_file"]'
	],
	[
		'using (var child = Process.Start(start)) {\n            try {\n                var handle = child.Handle;',
		'using (var child = Process.Start(start)) {\n            var handle = child.Handle;\n            try {'
	],
	['child.WaitForExit(5000)', 'true']
]) {
	assert.ok(compiledFixture.includes(from), 'the mutation must alter the actual native producer');
	assert.throws(
		() => checkCompiledFixtureNormalization(compiledFixture.replaceAll(from, to), compiledRuntime),
		from
	);
}
for (const [from, to] of [
	['identity.status,\n\t\t\t0,', 'result.status,\n\t\t\t0,'],
	['identity.status,\n\t\t\t0,', 'identity.status,\n\t\t\t1,'],
	['assert.equal(\n\t\t\tidentity.status,', 'assert.notEqual(\n\t\t\tidentity.status,'],
	["'foreign-executable'", "'ready'"],
	[' --identity-controls ', ' --unused '],
	[' --identity-controls-no-short-alias ', ' --unused '],
	['assert.equal(noShortAlias.status, 0', 'assert.equal(noShortAlias.status, 1'],
	["assert.equal(noShortAlias.stderr, ''", "assert.ok(noShortAlias.stderr === ''"],
	[
		"assert.equal(noShortAlias.stdout.trim(), identityMessage + 'unavailable (forced control).')",
		"assert.equal(noShortAlias.stdout.trim(), identityMessage + 'observed.')"
	],
	["assert.equal(identity.stderr, ''", "assert.ok(identity.stderr === ''"]
]) {
	assert.ok(compiledRuntime.includes(from), 'the mutation must alter the actual native control');
	assert.throws(
		() => checkCompiledFixtureNormalization(compiledFixture, compiledRuntime.replaceAll(from, to)),
		from
	);
}
// Native stderr is diagnostic input only; it cannot supply success or raw payload.
{
	const describe = require('./support/windows-launch-runtime.cjs').describeNativeIdentityFailure;
	assert.equal(
		typeof describe,
		'function',
		'the actual native status owner must expose its closed classifier'
	);
	const known = 'The native alias does not resolve to the exact controlled module.';
	const raw = 'private-error-payload-marker';
	const native = {
		stderr:
			'Unhandled Exception: System.InvalidOperationException: ' +
			known +
			'\r\n' +
			'   at WindowsLaunchChild.IdentityControls(String[] args) in C:\\' +
			raw +
			':line 1\r\n',
		stdout: raw
	};
	const closed = JSON.parse(describe(native, compiledFixture));
	assert.equal(closed.exception_type, 'System.InvalidOperationException');
	assert.equal(closed.fixture_refusal, known);
	assert.equal(
		JSON.parse(
			describe(
				{
					stderr: 'native.exe : Unhandled Exception: System.InvalidOperationException: ' + known
				},
				compiledFixture
			)
		).fixture_refusal,
		known
	);
	assert.deepEqual(closed.fixture_frames, ['IdentityControls']);
	assert.equal(closed.stderr_characters, native.stderr.length);
	assert.equal(closed.stdout_characters, raw.length);
	assert(!describe(native, compiledFixture).includes(raw));
	assert.equal(
		JSON.parse(
			describe(
				{
					stderr: 'Unhandled Exception: System.InvalidOperationException: ' + raw
				},
				compiledFixture
			)
		).fixture_refusal,
		'unobserved'
	);
	assert.equal(
		JSON.parse(
			describe(
				{
					stderr: 'Unhandled Exception: System.InvalidOperationException: ' + known + raw
				},
				compiledFixture
			)
		).fixture_refusal,
		'unobserved'
	);
	assert.equal(
		JSON.parse(describe({ stderr: 'System.Private' + raw + ': ' + raw }, compiledFixture))
			.exception_type,
		'unobserved'
	);
	assert.equal(
		JSON.parse(
			describe(
				{
					stderr: 'Unhandled Exception: System.ComponentModel.Win32Exception: ' + raw
				},
				compiledFixture
			)
		).exception_type,
		'System.ComponentModel.Win32Exception'
	);
	assert.equal(
		JSON.parse(
			describe(
				{
					stderr: 'Unhandled Exception: System.ComponentModel.Win32Exception: ' + raw
				},
				compiledFixture
			)
		).fixture_refusal,
		'unobserved'
	);
	assert.deepEqual(
		JSON.parse(describe({ stderr: 'at Private.' + raw + '()' }, compiledFixture)).fixture_frames,
		[]
	);
	assert.deepEqual(JSON.parse(describe({ stderr: { raw }, stdout: { raw } }, compiledFixture)), {
		exception_type: 'unobserved',
		fixture_refusal: 'unobserved',
		fixture_frames: [],
		stderr_characters: 0,
		stdout_characters: 0
	});
	assert(
		compiledRuntime.includes('describeNativeIdentityFailure(identity, fixtureSource)'),
		'the actual status assertion must consume the closed native stderr classifier'
	);
}

// The fixture must supply the canonical package location without relaxing recordWindows.
{
	const canonicalDirectory =
		require('./support/windows-launch-runtime.cjs').canonicalFixtureDirectory;
	assert.equal(
		typeof canonicalDirectory,
		'function',
		'the actual native owner must expose its directory admission'
	);
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-canonical-fixture-root-'));
	try {
		const target = path.join(owned, 'actual');
		const alias = path.join(owned, 'alias');
		fs.mkdirSync(target);
		fs.symlinkSync(target, alias, process.platform === 'win32' ? 'junction' : 'dir');
		const canonical = canonicalDirectory(alias);
		assert.equal(
			canonical,
			fs.realpathSync.native(target),
			'an actual alias must resolve through the native owner'
		);
		assert.notEqual(
			alias,
			canonical,
			'the positive control must have independently different spellings'
		);
		const originalIdentity = fs.statSync(alias, { bigint: true });
		const canonicalIdentity = fs.statSync(canonical, { bigint: true });
		assert.equal(originalIdentity.dev, canonicalIdentity.dev);
		assert.equal(
			originalIdentity.ino,
			canonicalIdentity.ino,
			'the canonical image must be the same physical directory'
		);
		const packageBytes = 'independent canonical package fixture';
		const canonicalPackage = path.join(canonical, 'Ergoptia.exe');
		const requestedPackage = path.join(alias, 'Ergoptia.exe');
		fs.writeFileSync(canonicalPackage, packageBytes);
		const native = windowsStartup();
		native.executable = canonicalPackage;
		native.receipt.executable = canonicalPackage;
		native.launched_sha256 = crypto.createHash('sha256').update(packageBytes).digest('hex');
		const observation = path.join(owned, 'observation.json');
		const output = path.join(owned, 'recorded.json');
		fs.writeFileSync(
			observation,
			JSON.stringify({
				marker_seen: true,
				crashed_early: false,
				marker_seconds: 1,
				native_startup: native
			})
		);
		const oldSha = process.env.GITHUB_SHA;
		try {
			process.env.GITHUB_SHA = 'a'.repeat(40);
			assert.throws(
				() => recordWindows(observation, requestedPackage, output),
				/not the launched executable/,
				'the old requested-spelling policy must fail the unchanged strict product validator'
			);
			assert.equal(fs.existsSync(output), false, 'an alias mismatch must publish no evidence');
			recordWindows(observation, canonicalPackage, output);
			assert.equal(
				JSON.parse(fs.readFileSync(output, 'utf8')).package_sha256,
				native.launched_sha256,
				'the native canonical fixture must record actual same-file package bytes'
			);
		} finally {
			if (oldSha === undefined) delete process.env.GITHUB_SHA;
			else process.env.GITHUB_SHA = oldSha;
		}
		const foreign = path.join(owned, 'foreign');
		fs.mkdirSync(foreign);
		const foreignPort = {
			statSync: fs.statSync,
			realpathSync: { native: () => foreign }
		};
		assert.throws(
			() => canonicalDirectory(alias, foreignPort),
			/another file/,
			'a native image of a foreign directory must not replace the actual owned directory'
		);
		let physicalReads = 0;
		const foreignDevice = {
			statSync: () => ({
				isDirectory: () => true,
				dev: originalIdentity.dev + (physicalReads++ === 0 ? 0n : 1n),
				ino: originalIdentity.ino
			}),
			realpathSync: { native: () => target }
		};
		assert.throws(
			() => canonicalDirectory(alias, foreignDevice),
			/another device/,
			'equal file indices on another device do not establish physical ownership'
		);
		assert.throws(
			() =>
				canonicalDirectory(alias, {
					statSync: fs.statSync,
					realpathSync: { native: () => 'relative-directory' }
				}),
			/actual absolute native directory/
		);
		const file = path.join(owned, 'regular-file');
		fs.writeFileSync(file, 'actual regular file');
		assert.throws(() => canonicalDirectory(file), /must be directories/);
		const unknownIdentity = {
			statSync: () => ({ isDirectory: () => true, dev: 0n, ino: 0n }),
			realpathSync: { native: () => target }
		};
		assert.throws(() => canonicalDirectory(alias, unknownIdentity), /independent file identities/);
		const textualIdentity = {
			statSync: () => ({ isDirectory: () => true, dev: '1', ino: '1' }),
			realpathSync: { native: () => target }
		};
		assert.throws(() => canonicalDirectory(alias, textualIdentity), /independent file identities/);
		assert.equal(
			fs.existsSync(target),
			true,
			'refused projections must not retire the actual fixture'
		);
		assert.equal(
			fs.existsSync(foreign),
			true,
			'foreign identity refusal must not delete a sibling'
		);
	} finally {
		fs.rmSync(owned, { recursive: true, force: true });
	}
	assert.ok(
		compiledRuntime.includes('const temporary = canonicalFixtureDirectory(acquiredDirectory);')
	);
	assert.ok(
		compiledRuntime.includes('fs.rmSync(acquiredDirectory, { recursive: true, force: true });')
	);
}

// The launch job has no npm install: every native control must load with builtins only.
{
	const childProcess = require('node:child_process');
	const runtimePath = require.resolve('./support/windows-startup-log-runtime.cjs');
	const result = childProcess.spawnSync(
		process.execPath,
		[
			'-e',
			`
		const Module = require('node:module');
		const originalLoad = Module._load;
		Module._load = function(request, parent, isMain) {
			if (!Module.isBuiltin(request) && !/^[.#]/.test(request) && !require('node:path').isAbsolute(request))
				throw new Error('Third-party modules are unavailable in the native launch job');
			return originalLoad.call(this, request, parent, isMain);
		};
		const runtime = require(process.argv[1]);
		if (typeof runtime !== 'function' || typeof runtime.readStartupLogCatalog !== 'function')
			throw new Error('The actual native catalogue owner was not loaded');
	`,
			runtimePath
		],
		{ encoding: 'utf8', timeout: HANG_BOUND_MS, windowsHide: true }
	);
	assert.ok(
		!result.error && result.status === 0,
		'the actual native runtime must load without third-party modules'
	);
	assert.equal(result.stderr, '');
	const readCatalog = require(runtimePath).readStartupLogCatalog;
	const recipe = pipeline.runOf(
		pipeline.step(
			pipeline.job('launch-windows'),
			'Smoke test compiled Ergoptia.exe (crash-on-launch guard)'
		)
	);
	const actual = readCatalog(recipe);
	assert.ok(
		actual.segments.length > 0,
		'the real canonical TOML catalogue must be admitted by its native workflow reader'
	);
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-native-log-catalog-'));
	try {
		// The program reads the catalogue at its repository place and the
		// application name from the product manifest of that repository, so the
		// fixture repository keeps both where the real command names them.
		const command = recipe.find((line) => line.includes('$catalogJson = & python -c '));
		const fixtureRecipe = [command];
		const catalogRelative = /"\$env:GITHUB_WORKSPACE\\([^"\r\n]+)"/.exec(command)[1].split('\\');
		const catalogPath = path.join(directory, ...catalogRelative);
		fs.mkdirSync(path.dirname(catalogPath), { recursive: true });
		const productsSegments = /\.parents\[\d+\]((?:\/"[^"]+")+)/
			.exec(command)[1]
			.split('/')
			.filter(Boolean)
			.map((segment) => JSON.parse(segment));
		const productsPath = path.join(directory, ...productsSegments);
		fs.mkdirSync(path.dirname(productsPath), { recursive: true });
		fs.writeFileSync(
			productsPath,
			JSON.stringify({ products: { app: { current: { owned_field: 'owned-name' } } } })
		);
		fs.writeFileSync(
			catalogPath,
			'[app]\nfolder_name_field="owned_field"\n[logs.windows]\nbase="PRIVATE_ROOT"\nsegments=["{app}","trace"]\n[logs.files]\nunified_prefix="daily_"\nextension=".txt"\n'
		);
		assert.deepEqual(
			readCatalog(fixtureRecipe, directory),
			{
				base: 'PRIVATE_ROOT',
				segments: ['owned-name', 'trace'],
				prefix: 'daily_',
				extension: '.txt'
			},
			'the existing Python source command must resolve independent TOML fields and the application placeholder'
		);
		fs.writeFileSync(catalogPath, '[app\nPRIVATE_CATALOG_ERROR');
		assert.throws(
			() => readCatalog(fixtureRecipe, directory),
			/native log catalogue reader refused/
		);
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
	const valid = { status: 0, stdout: JSON.stringify(actual), stderr: '' };
	for (const response of [
		{ ...valid, status: null, signal: 'SIGTERM' },
		{ ...valid, status: 1 },
		{ ...valid, error: new Error('PRIVATE_CATALOG_ERROR') },
		{ ...valid, stdout: 'PRIVATE_CATALOG_ERROR' },
		{ ...valid, stderr: 'PRIVATE_CATALOG_ERROR' },
		{ ...valid, stdout: '{}' },
		{ ...valid, stdout: JSON.stringify({ ...actual, segments: ['..'] }) },
		{ ...valid, stdout: JSON.stringify({ ...actual, prefix: false }) }
	]) {
		assert.throws(
			() => readCatalog(recipe, pipeline.ROOT, () => response),
			(error) => !/PRIVATE_CATALOG_ERROR/.test(error.message),
			'native reader refusal must not project private streams'
		);
	}

	// Independent closed receipts distinguish native refusal without projecting private data.
	const refusalPrefix = 'the actual native log catalogue reader refused';
	const closedRefusals = [
		[
			'timeout',
			{ error: { code: 'ETIMEDOUT' }, status: null, signal: 'SIGTERM' },
			'present; status=null; error=ETIMEDOUT; signal=SIGTERM'
		],
		[
			'missing-program',
			{ error: { code: 'ENOENT' }, status: null, signal: null },
			'present; status=null; error=ENOENT; signal=NONE'
		],
		[
			'access-refused',
			{ error: { code: 'EACCES' }, status: null },
			'present; status=null; error=EACCES; signal=NONE'
		],
		[
			'buffer-refused',
			{ error: { code: 'ENOBUFS' }, status: null },
			'present; status=null; error=ENOBUFS; signal=NONE'
		],
		['nonzero', { status: 7, signal: null }, 'present; status=7; error=NONE; signal=NONE'],
		['null-status', { status: null }, 'present; status=null; error=NONE; signal=NONE'],
		['absent-result', undefined, 'absent; status=null; error=NONE; signal=NONE'],
		['null-result', null, 'absent; status=null; error=NONE; signal=NONE'],
		[
			'private-code',
			{
				error: {
					code: 'PRIVATE_CATALOG_ERROR',
					message: 'PRIVATE_CATALOG_ERROR'
				},
				status: -2,
				signal: 'PRIVATE_CATALOG_ERROR'
			},
			'present; status=-2; error=OTHER; signal=OTHER'
		],
		[
			'string-error',
			{ error: 'PRIVATE_CATALOG_ERROR', status: null },
			'present; status=null; error=OTHER; signal=NONE'
		],
		[
			'integer-error',
			{ error: 17, status: null },
			'present; status=null; error=OTHER; signal=NONE'
		],
		[
			'invalid-status',
			{ error: true, status: 'PRIVATE_CATALOG_ERROR', signal: 17 },
			'present; status=null; error=OTHER; signal=OTHER'
		],
		[
			'private-code-getter',
			{
				error: {
					get code() {
						throw 'PRIVATE_CATALOG_ERROR';
					}
				},
				status: null
			},
			'present; status=null; error=OTHER; signal=NONE'
		],
		[
			'private-signal-getter',
			{
				error: true,
				status: null,
				get signal() {
					throw 'PRIVATE_CATALOG_ERROR';
				}
			},
			'present; status=null; error=OTHER; signal=OTHER'
		]
	];
	for (const [name, response, fields] of closedRefusals) {
		let observed;
		assert.throws(
			() => readCatalog(recipe, pipeline.ROOT, () => response),
			(error) => {
				observed = error;
				return error instanceof assert.AssertionError;
			},
			`${name}: the original native result predicate must still refuse`
		);
		assert.equal(
			observed.message,
			`${refusalPrefix} [result=${fields}]`,
			`${name}: the exact closed refusal receipt must remain observable`
		);
		assert.doesNotMatch(
			observed.message,
			/PRIVATE_CATALOG_ERROR/,
			`${name}: no private result field may escape`
		);
	}
	// The existing execute boundary propagates thrown values by exact identity.
	for (const thrown of ['PRIVATE_CATALOG_ERROR', 17, null, new Error('PRIVATE_CATALOG_ERROR')]) {
		let caught = false;
		try {
			readCatalog(recipe, pipeline.ROOT, () => {
				throw thrown;
			});
		} catch (error) {
			caught = true;
			assert.equal(error, thrown, 'execute exceptions retain their original identity');
		}
		assert.equal(caught, true, 'the original execute exception must propagate');
	}
	assert.deepEqual(
		readCatalog(recipe, pipeline.ROOT, (program, arguments_, options) => {
			assert.equal(program, 'python', 'the original workflow command remains the executable');
			assert.equal(arguments_[0], '-c', 'the original catalogue script invocation is unchanged');
			assert.equal(
				options.timeout,
				HANG_BOUND_MS,
				'diagnostics never relax the native read deadline'
			);
			assert.equal(options.maxBuffer, 65536, 'diagnostics never relax the native stream bound');
			return valid;
		}),
		actual,
		'the original valid native result is still admitted unchanged'
	);

	assert.throws(() => readCatalog([]), /one actual owner/);
	const command = recipe.find((line) => line.includes('$catalogJson = & python -c '));
	assert.throws(() => readCatalog([command, command]), /one actual owner/);
	assert.throws(
		() =>
			readCatalog([
				command.replace(
					/"\$env:GITHUB_WORKSPACE\\[^"\r\n]+"/,
					'"$env:GITHUB_WORKSPACE\\..\\catalog.toml"'
				)
			]),
		/inside its repository/
	);
}

// Exercise the actual Windows consumer after the catalogue reader returns its flat packet.
{
	const vm = require('node:vm');
	const runtimePath = require.resolve('./support/windows-startup-log-runtime.cjs');
	const module = { exports: {} };
	const cases = [];
	const ownedRoots = new Set();
	let catalogueCalls = 0;
	const catalog = {
		base: 'ERGOPTI_TEST_LOG_ROOT',
		segments: ['independent-app', 'trace'],
		prefix: 'independent_daily_',
		extension: '.txt'
	};
	function nativeSpawn(program, arguments_, options) {
		if (program === 'python') {
			catalogueCalls++;
			assert.equal(arguments_[0], '-c');
			assert.equal(options.timeout, HANG_BOUND_MS);
			return { status: 0, stdout: JSON.stringify(catalog), stderr: '' };
		}
		assert.equal(program, 'pwsh.exe', 'only the actual native collector boundary is replaced');
		assert.deepEqual(Array.from(arguments_.slice(0, 3)), [
			'-NoProfile',
			'-NonInteractive',
			'-File'
		]);
		assert.equal(
			options.timeout,
			HANG_BOUND_MS,
			'the existing native collector keeps its deadline'
		);
		const defaultRoot = options.env.ERGOPTI_TEST_LOG_ROOT;
		assert.equal(
			typeof defaultRoot,
			'string',
			'the flat catalogue base owns the native environment'
		);
		assert.equal(path.basename(defaultRoot), 'private-local-app-data');
		assert.equal(options.env.GITHUB_WORKSPACE, pipeline.ROOT);
		const scenario = path.dirname(defaultRoot);
		ownedRoots.add(path.dirname(scenario));
		const smoke = options.env.ERGOPTI_STARTUP_SMOKE_DIR !== '';
		const selected = smoke ? options.env.ERGOPTI_STARTUP_SMOKE_DIR : defaultRoot;
		assert.equal(path.dirname(selected), scenario);
		const observer = fs.readFileSync(arguments_[3], 'utf8');
		assert.ok(observer.includes('Write-StartupOwnershipEvidence $proc'));
		const bootstrap = path.join(selected, 'independent-app', 'trace', 'bootstrap.log');
		const present = fs.existsSync(bootstrap);
		cases.push(`${smoke ? 'smoke' : 'normal'}-${present ? 'present' : 'absent'}`);
		const logs = ['bootstrap.log', 'independent_daily_2026-10-04.txt'];
		const rows = logs.map((log) => {
			if (!present)
				return {
					log,
					status: 'unavailable',
					cause: 'Owned fixture log is absent.'
				};
			const bytes = fs.readFileSync(bootstrap);
			return {
				log,
				status: 'observed',
				size_bytes: bytes.length,
				read_bytes: 4096,
				truncated: true,
				tail: bytes.subarray(bytes.length - 4096).toString('utf8')
			};
		});
		return {
			status: 0,
			stdout: rows.map((row) => JSON.stringify(row)).join('\n'),
			stderr: ''
		};
	}
	vm.runInNewContext(
		fs.readFileSync(runtimePath, 'utf8'),
		{
			module,
			exports: module.exports,
			process: { platform: 'win32', env: {} },
			Buffer,
			console: { log() {} },
			require(name) {
				if (name === 'node:child_process') return { spawnSync: nativeSpawn };
				if (name === '../ci-pipeline.cjs') return pipeline;
				if (name === '../lib/hang-bound.cjs') return { HANG_BOUND_MS };
				return require(name);
			}
		},
		{ filename: runtimePath, timeout: HANG_BOUND_MS }
	);
	assert.equal(typeof module.exports, 'function');
	module.exports();
	assert.equal(catalogueCalls, 1, 'the real consumer acquires one strict catalogue packet');
	assert.deepEqual(cases, ['smoke-present', 'smoke-absent', 'normal-present', 'normal-absent']);
	assert.equal(ownedRoots.size, 1, 'all four actual scenarios share one acquired fixture owner');
	for (const directory of ownedRoots)
		assert.equal(fs.existsSync(directory), false, 'the actual consumer retires its fixture');
}

require('./support/windows-launch-runtime.cjs')();

require('./support/windows-startup-log-runtime.cjs')();

// CI_INSTALLED_ARCHIVE_EVIDENCE_BEGIN
{
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ci-installed-archive-evidence-'));
	try {
		const observation = path.join(root, 'result.json');
		fs.writeFileSync(observation, JSON.stringify({ scenario: 'upgraded', failures: [] }));
		const previousSha = process.env.GITHUB_SHA,
			previousRunner = process.env.MATRIX_RUNNER;
		try {
			process.env.GITHUB_SHA = 'a'.repeat(40);
			process.env.MATRIX_RUNNER = 'macos-15';
			for (const extension of ['tar.xz', 'zip']) {
				const selected = path.join(root, 'installed.' + extension);
				const unselected = path.join(root, 'other-' + extension);
				const output = path.join(root, 'evidence-' + extension + '.json');
				fs.writeFileSync(selected, 'Actual installed immutable bytes: ' + extension);
				fs.writeFileSync(unselected, 'Another valid archive, never installed');
				recordMac(observation, selected, output);
				const actual = JSON.parse(fs.readFileSync(output));
				assert.equal(
					actual.package_sha256,
					crypto.createHash('sha256').update(fs.readFileSync(selected)).digest('hex')
				);
				assert.notEqual(
					actual.package_sha256,
					crypto.createHash('sha256').update(fs.readFileSync(unselected)).digest('hex')
				);
				assert.equal(actual.scenario, 'upgraded');
				assert.deepEqual(actual.failures, []);
			}
		} finally {
			if (previousSha === undefined) delete process.env.GITHUB_SHA;
			else process.env.GITHUB_SHA = previousSha;
			if (previousRunner === undefined) delete process.env.MATRIX_RUNNER;
			else process.env.MATRIX_RUNNER = previousRunner;
		}
	} finally {
		fs.rmSync(root, { recursive: true });
	}
	console.log('Actual installed-archive evidence controls: 2');
}
// CI_INSTALLED_ARCHIVE_EVIDENCE_END

// The cold proof supplements all existing job/launch assertions.
const {
	verifyColdBootstrapRecords,
	recordColdMac,
	readColdBootstrapEvidence
} = require('./desktop-ci-evidence.cjs');
// The fixture receipt is the macOS 15 cold cell's; a rejection must come from
// the mutation, so the one expected runner is always supplied.
const COLD_RUNNERS = ['macos-15'];
verifyColdBootstrapRecords([coldBootstrapRecord()], 'a'.repeat(40), COLD_RUNNERS);
// Both cold-receiving cells, in either order, and nothing else.
verifyColdBootstrapRecords(
	[{ ...coldBootstrapRecord(), runner: 'macos-latest' }, coldBootstrapRecord()],
	'a'.repeat(40),
	['macos-15', 'macos-latest']
);
for (const runners of [[], ['macos-15', 'macos-15'], ['ubuntu-latest'], undefined])
	assert.throws(
		() => verifyColdBootstrapRecords([coldBootstrapRecord()], 'a'.repeat(40), runners),
		/Invalid expected cold bootstrap runners/
	);
let coldRejections = 0;
function rejectCold(mutate) {
	const records = [coldBootstrapRecord()];
	mutate(records);
	assert.throws(() => verifyColdBootstrapRecords(records, 'a'.repeat(40), COLD_RUNNERS));
	coldRejections += 1;
}
rejectCold((records) => {
	records[0].runner = 'macos-latest';
});
rejectCold((records) => records.pop());
rejectCold((records) => records.push(structuredClone(records[0])));
for (const field of Object.keys(coldBootstrapRecord()))
	rejectCold((records) => {
		delete records[0][field];
	});
for (const [field, value] of [
	['sha', 'b'.repeat(40)],
	['build_commit', 'b'.repeat(40)],
	['status', 'failed'],
	['architecture', 'x86_64'],
	['platform', 'linux'],
	['runtime_environment', 'stock host physically missing Python'],
	['signature_verified', false],
	['cleanup', false],
	['helpers_retired', false],
	['managed_runtime_isolated_exec', false],
	['imports', 'skipped'],
	['uv', 'uv 0.12.20'],
	['python', '3.11.15'],
	['fingerprint', 'foreign']
])
	rejectCold((records) => {
		records[0].receipt[field] = value;
	});
for (const field of Object.keys(coldBootstrapRecord().receipt))
	rejectCold((records) => {
		delete records[0].receipt[field];
	});
for (const field of [
	'group_retired',
	'guardian_reaped',
	'pty_eof',
	'handles_closed',
	'status_valid',
	'source_admitted'
])
	for (const value of [false, null, 1, 'true'])
		rejectCold((records) => {
			records[0].receipt.caller.physical_receipt[field] = value;
		});
for (const [field, value] of [
	['tasks', true],
	['tasks', 2],
	['worker_status', false],
	['worker_status', 74],
	['worker_pid', 0],
	['python_resolver', 'forced missing Python test adapter'],
	['python_state', 'ready'],
	['native_python_candidates_count', true],
	['native_python_candidates_count', 1],
	['receipt_removed', false],
	['receipt_retired', false],
	['nonce', 'foreign'],
	['native_cli', ['--managed-pty-worker', '600000']],
	['source_sha256', '0'.repeat(64)]
])
	rejectCold((records) => {
		records[0].receipt.caller[field] = value;
	});
for (const field of Object.keys(coldBootstrapRecord().receipt.caller))
	rejectCold((records) => {
		delete records[0].receipt.caller[field];
	});
rejectCold((records) => {
	records[0].receipt.sources['macos/ai/engine/ensure-mlx-deps.sh'] = '0'.repeat(64);
});
rejectCold((records) => {
	delete records[0].receipt.sources['macos/ai/adapters/python_interpreter.lua'];
});
rejectCold((records) => {
	const probe = `${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.lua`;
	records[0].receipt.diagnostics[probe] = '0'.repeat(64);
});
rejectCold((records) => {
	records[0].receipt.official_hammerspoon.sha256 = '0'.repeat(64);
});
rejectCold((records) => {
	records[0].receipt.official_hammerspoon.bytes = 9704558;
});
for (const [field, value] of [
	['read_denied', false],
	['read_denied', 1],
	['exec_denied', false],
	['exec_denied', 1],
	['native', 1],
	['inode', 0],
	['device', null],
	['bytes', 0],
	['sha256', ''],
	['path', '/foreign/python']
])
	rejectCold((records) => {
		records[0].receipt.isolation.observations[0][field] = value;
	});
rejectCold((records) => {
	records[0].receipt.isolation.observations = [];
});
rejectCold((records) => {
	records[0].receipt.isolation.observations.push(records[0].receipt.isolation.observations[0]);
});
rejectCold((records) => {
	records[0].receipt.isolation.host_files_preserved = false;
});
rejectCold((records) => {
	records[0].receipt.isolation.paths.pop();
});
rejectCold((records) => {
	records[0].receipt.isolation.paths.push('/usr/bin/python3');
});
rejectCold((records) => {
	records[0].receipt.isolation.profile_sha256 = '0'.repeat(64);
});
rejectCold((records) => {
	records[0].receipt.caller.denied_runtime_paths = [];
});

// Exact uint64 transport is independently pinned to actual APFS and boundary literals.
for (const field of ['device', 'inode']) {
	for (const value of ['1', '9007199254740993', '1152921500312523020', '18446744073709551615']) {
		const records = [coldBootstrapRecord()];
		records[0].receipt.isolation.observations[0][field] = value;
		verifyColdBootstrapRecords(records, 'a'.repeat(40), COLD_RUNNERS);
	}
	for (const value of [
		undefined,
		null,
		true,
		false,
		1,
		27,
		123,
		Number('1152921500312523020'),
		9007199254740992,
		1.5,
		NaN,
		Infinity,
		'',
		'0',
		'00',
		'01',
		'-1',
		'+1',
		'1.0',
		'1e3',
		' 1',
		'1 ',
		'1\n',
		'1\r',
		'1\r\n',
		'1\u2028',
		'1\u2029',
		'18446744073709551616',
		'99999999999999999999',
		'100000000000000000000'
	])
		rejectCold((records) => {
			records[0].receipt.isolation.observations[0][field] = value;
		});
}
console.log('Cold exact uint64 identity controls: 8 admissions, 60 refusals');

/** Pins a native arm64 full application job after packaging and without publication. */
function checkColdJob(body) {
	// Nine: the pinned Go is read, then installed, so the application can build its proxy relay.
	const role = macRoleBody(body, 'cold-bootstrap-native', 9);
	assert.match(
		role,
		/uses: actions\/setup-go@v5\n(?:.*\n)*?\s+go-version: \$\{\{ steps\.cold-go-pin\.outputs\.version \}\}/
	);
	const prerequisites = pipeline.step(role, 'Require actual arm64 cold runtime prerequisites');
	assert.match(prerequisites, /test -x \/usr\/bin\/sandbox-exec/);
	assert.match(prerequisites, /test \"\$\(uname -m\)\" = arm64/);
	const build = pipeline.step(role, 'Build independent signed cold application');
	const receive = pipeline.step(role, 'Receive actual isolated cold native MLX bootstrap');
	for (const step of [prerequisites, build, receive]) {
		assert.equal(pipeline.stepField(step, 'if'), Mac.condition('cold-bootstrap-native'));
		assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
		assert.equal(pipeline.stepField(step, 'shell'), 'bash');
	}
	assert.match(build, /ERGOPTI_BUILD_COMMIT: \$\{\{ github.sha \}\}/);
	assert.match(build, /ERGOPTI_RELEASE: 'false'/);
	assert.match(build, /HAMMERSPOON_VERSION: '1\.1\.1'/);
	assert.match(
		build,
		new RegExp(String.raw`bash ${repoPaths.expand('{tools.build}')}/macos/build_macos_app.sh`)
	);
	assert.match(build, /codesign --verify --deep --strict build\/macos\/Ergoptia.app/);
	assert.doesNotMatch(
		role,
		/--native-helper-only|brew install|gh release|TCC\.db|tccutil|continue-on-error|sudo rm|rm -rf.*(?:uv|python)/
	);
	assert.match(
		receive,
		new RegExp(
			String.raw`python3 ${repoPaths.expand('{tools}')}/diagnostics/macos/launch/macos_cold_bootstrap.py`
		)
	);
	assert.match(receive, /--app "\$PWD\/build\/macos\/Ergoptia.app"/);
	assert.match(receive, /record-cold-macos/);
	const upload = pipeline.step(role, 'Retain native cold bootstrap evidence');
	assert.equal(
		pipeline.stepField(upload, 'if'),
		Mac.condition('cold-bootstrap-native', 'always()')
	);
	assert.match(upload, /if-no-files-found: error/);
	assert.match(upload, /overwrite: true/);
	assert.match(upload, /cold-bootstrap-evidence\.json/);
}
const coldJob = pipeline.job(Mac.stage['cold-bootstrap-native']);
checkColdJob(coldJob);
for (const [from, to] of [
	['    needs:\n      - package-macos\n', ''],
	['    needs:\n      - package-macos', 'needs: []'],
	['    needs:\n      - package-macos', 'needs: [test-linux]'],
	['    needs:\n      - package-macos', 'needs: [e2e-hs]'],
	['    needs:\n      - package-macos', 'needs: [e2e-hs, package-macos]'],
	['    needs:\n      - package-macos', 'needs: [cold-bootstrap-native]'],
	[
		'runs-on: ${{ fromJSON(needs.package-macos.outputs.testbuild_metadata)[matrix.lot].runner }}',
		'runs-on: ubuntu-latest'
	],
	[
		'timeout-minutes: ${{ fromJSON(needs.package-macos.outputs.testbuild_metadata)[matrix.lot].timeout_minutes }}',
		'timeout-minutes: 5'
	],
	[
		'runs-on: ${{ fromJSON(needs.package-macos.outputs.testbuild_metadata)[matrix.lot].runner }}',
		'needs: package-macos\n    runs-on: ${{ fromJSON(needs.package-macos.outputs.testbuild_metadata)[matrix.lot].runner }}'
	],
	["ERGOPTI_RELEASE: 'false'", "ERGOPTI_RELEASE: 'true'"],
	[
		`bash ${repoPaths.rel('tools.build')}/macos/build_macos_app.sh`,
		`bash ${repoPaths.rel('tools.build')}/macos/build_macos_app.sh --native-helper-only`
	],
	[
		`python3 ${repoPaths.rel('tools')}/diagnostics/macos/launch/macos_cold_bootstrap.py`,
		'echo skipped cold receiving'
	],
	['record-cold-macos', 'record-macos'],
	['if-no-files-found: error', 'if-no-files-found: warn'],
	['if: ' + Mac.condition('cold-bootstrap-native', 'always()'), 'if: success()'],
	['shell: bash', 'if: false\n        shell: bash']
]) {
	const metadata = /^(?:    )?(?:needs:|runs-on:|timeout-minutes:)/.test(from);
	const owner = metadata
		? coldJob
		: Mac.selected(coldJob, 'cold-bootstrap-native').find((step) => step.body.includes(from))?.body;
	assert.ok(owner, 'one real cold role source mutation owner');
	const changed = coldJob.replace(owner, () => owner.replace(from, to));
	assert.notEqual(changed, coldJob);
	assert.throws(() => checkColdJob(changed), from);
}
// The macOS 26 launch lot receives the same cold MLX bootstrap after its
// scenarios, from an application it builds, and records it under its runner.
const LOT_COLD = "env.MACOS_STAGE_ARCHITECTURE == 'host' && ";
/** Pins the cold receiving of the macOS 26 lot, guarded to that lot alone. */
function checkLotColdSteps(job) {
	const steps = pipeline.steps(job);
	const index = (name) => {
		const found = steps.findIndex((step) => step.name === name);
		assert.ok(found >= 0 && steps.filter((step) => step.name === name).length === 1, name);
		return found;
	};
	const after = index('Retain failed launch evidence of this attempt');
	const at = [
		'Require actual arm64 cold runtime prerequisites on macOS 26',
		'Build independent signed cold application on macOS 26',
		'Receive actual isolated cold native MLX bootstrap on macOS 26',
		'Retain native cold bootstrap evidence of macOS 26'
	].map(index);
	assert.ok(
		at.every((value, position) => value > after && (position === 0 || value > at[position - 1])),
		'the lot receives the cold bootstrap after every scenario, in order'
	);
	const [prerequisites, build, receive, upload] = at.map((position) => steps[position].body);
	assert.equal(
		pipeline.stepField(prerequisites, 'if'),
		Mac.condition('launch', LOT_COLD + '!cancelled()')
	);
	assert.equal(pipeline.stepField(prerequisites, 'id'), 'lot-cold-prerequisites');
	assert.match(prerequisites, /test -x \/usr\/bin\/sandbox-exec/);
	assert.match(prerequisites, /test "\$\(uname -m\)" = arm64/);
	assert.equal(
		pipeline.stepField(build, 'if'),
		Mac.condition(
			'launch',
			LOT_COLD + "!cancelled() && steps.lot-cold-prerequisites.outcome == 'success'"
		)
	);
	assert.equal(pipeline.stepField(build, 'id'), 'lot-cold-app');
	assert.match(build, /ERGOPTI_BUILD_COMMIT: \$\{\{ github.sha \}\}/);
	assert.match(build, /ERGOPTI_RELEASE: 'false'/);
	assert.match(build, /HAMMERSPOON_VERSION: '1\.1\.1'/);
	assert.match(
		build,
		new RegExp(
			String.raw`bash ${repoPaths.expand('{tools.build}')}/macos/build_macos_app.sh 2>&1 \| tee `
		)
	);
	assert.match(build, /codesign --verify --deep --strict build\/macos\/Ergoptia.app/);
	assert.equal(
		pipeline.stepField(receive, 'if'),
		Mac.condition('launch', LOT_COLD + "!cancelled() && steps.lot-cold-app.outcome == 'success'")
	);
	assert.match(
		receive,
		new RegExp(
			String.raw`python3 ${repoPaths.expand('{tools}')}/diagnostics/macos/launch/macos_cold_bootstrap.py`
		)
	);
	assert.match(receive, /--app "\$PWD\/build\/macos\/Ergoptia.app"/);
	assert.match(
		receive,
		new RegExp(
			String.raw`node ${repoPaths.expand('{tools.test}')}/desktop-ci-evidence.cjs record-cold-macos`
		)
	);
	for (const step of [prerequisites, build, receive]) {
		assert.equal(pipeline.stepField(step, 'continue-on-error'), null);
		assert.equal(pipeline.stepField(step, 'shell'), 'bash');
	}
	assert.equal(pipeline.stepField(upload, 'if'), Mac.condition('launch', LOT_COLD + 'always()'));
	assert.match(
		upload,
		/name: cold-bootstrap-native-\$\{\{ inputs.release && 'release' \|\| 'ci' \}\}-\$\{\{ env.MACOS_STAGE_RUNNER \}\}$/m
	);
	assert.match(upload, /if-no-files-found: error/);
	assert.match(upload, /cold-bootstrap-evidence\.json/);
}
const launchJob = pipeline.job('launch');
checkLotColdSteps(launchJob);
for (const [from, to] of [
	[
		"Receive actual isolated cold native MLX bootstrap on macOS 26\n        if: ${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launch' && (env.MACOS_STAGE_ARCHITECTURE == 'host' && ",
		"Receive actual isolated cold native MLX bootstrap on macOS 26\n        if: ${{ steps.stage-admission.outcome == 'success' && env.MACOS_STAGE_ROLE == 'launch' && ("
	],
	[
		`          ERGOPTI_RELEASE: 'false'\n          HAMMERSPOON_VERSION: '1.1.1'\n          GH_OWNER: \${{ github.repository_owner }}\n          GH_REPO: \${{ github.event.repository.name }}\n        run: |\n          set -euo pipefail\n          # A real ad-hoc signature suffices for native receiving. The fresh\n          # Sparkle key is used only in this unpublished test application.\n          export SPARKLE_PUBLIC_KEY="$(python3 -c 'import base64,secrets;print(base64.b64encode(secrets.token_bytes(32)).decode())')"\n          bash ${repoPaths.rel('tools.build')}/macos/build_macos_app.sh 2>&1 | tee "$RUNNER_TEMP/cold-bootstrap-application-build.log"\n          codesign --verify --deep --strict build/macos/Ergoptia.app 2>&1 | tee -a "$RUNNER_TEMP/cold-bootstrap-application-build.log"\n\n      - name: Receive actual isolated cold native MLX bootstrap on macOS 26`,
		`          ERGOPTI_RELEASE: 'true'\n          HAMMERSPOON_VERSION: '1.1.1'\n          GH_OWNER: \${{ github.repository_owner }}\n          GH_REPO: \${{ github.event.repository.name }}\n        run: |\n          set -euo pipefail\n          # A real ad-hoc signature suffices for native receiving. The fresh\n          # Sparkle key is used only in this unpublished test application.\n          export SPARKLE_PUBLIC_KEY="$(python3 -c 'import base64,secrets;print(base64.b64encode(secrets.token_bytes(32)).decode())')"\n          bash ${repoPaths.rel('tools.build')}/macos/build_macos_app.sh 2>&1 | tee "$RUNNER_TEMP/cold-bootstrap-application-build.log"\n          codesign --verify --deep --strict build/macos/Ergoptia.app 2>&1 | tee -a "$RUNNER_TEMP/cold-bootstrap-application-build.log"\n\n      - name: Receive actual isolated cold native MLX bootstrap on macOS 26`
	],
	[
		`          node ${repoPaths.rel('tools.test')}/desktop-ci-evidence.cjs record-cold-macos \\\n            "$RUNNER_TEMP/native-cold-bootstrap/receipt.json" \\\n            "$RUNNER_TEMP/native-cold-bootstrap/cold-bootstrap-evidence.json"\n\n      - name: Retain native cold bootstrap evidence of macOS 26`,
		'\n      - name: Retain native cold bootstrap evidence of macOS 26'
	],
	[
		"cold-bootstrap-native-${{ inputs.release && 'release' || 'ci' }}-${{ env.MACOS_STAGE_RUNNER }}",
		"cold-bootstrap-native-${{ inputs.release && 'release' || 'ci' }}-macos-15"
	],
	["steps.lot-cold-app.outcome == 'success'", "steps.lot-cold-prerequisites.outcome == 'success'"]
]) {
	assert.equal(
		launchJob.split(from).length,
		2,
		'unique lot cold mutation anchor: ' + from.slice(0, 60)
	);
	assert.throws(() => checkLotColdSteps(launchJob.replace(from, () => to)), from.slice(0, 60));
}
assert.ok(pipeline.needsOf(pipeline.job('apple-ok')).includes('apple-launch'));
assert.ok(
	MacRoles.applePlan('testbuild', {
		source_sha: 'a'.repeat(40),
		run_id: '1',
		event_name: 'push',
		release: true,
		complete: true,
		scenarios: ['clean', 'karabiner_config', 'upgraded']
	}).some((row) => row.role === 'cold-bootstrap-native')
);
assert.match(
	pipeline.step(pipeline.job('apple-ok'), 'Download the cold bootstrap evidence of this run'),
	/cold-bootstrap-native-/
);
console.log(
	`[OK] Cold native verdict retained existing launch/job assertions and rejected ${coldRejections} independent receipt mutations plus 16 workflow mutations.`
);

// A compiler failure must retain its actual transcript before unrelated tests.
for (const [job, buildName, uploadName, transcript, caller, uploadInAction] of [
	[
		'package-macos',
		'Build release launcher',
		'Retain launcher build diagnostics',
		'macos-release-launcher-build.log',
		'Build, sign and upload the application',
		true
	],
	[
		'package-macos',
		'Build Ergoptia.app',
		'Retain application build diagnostics',
		'macos-application-build.log',
		'Build, sign and upload the application',
		true
	],
	[
		'cold-bootstrap-native',
		'Build independent signed cold application',
		'Retain native cold bootstrap evidence',
		'cold-bootstrap-application-build.log',
		null,
		false
	],
	[
		'managed-ollama-native',
		'Build the actual launcher native transport roles',
		'Retain actual native producer, catalogue and receiving evidence',
		'managed-ollama-launcher-build.log',
		null,
		false
	],
	[
		'managed-ollama-build',
		'Build and admit the actual native source asset',
		'Retain the clean native source build evidence',
		'managed-ollama-producer-build.log',
		'Build the clean native source asset',
		false
	]
]) {
	const body = pipeline.job(Mac.stage[job]);
	const build = pipeline.step(body, buildName);
	const upload = pipeline.step(body, uploadName);
	// A build that lives in a shared composite action (219235410f) carries the
	// role guard on the action call; an upload inside that action runs whatever
	// the build step did, one in the job keeps the role guard around always().
	if (caller !== null)
		assert.equal(pipeline.stepField(pipeline.step(body, caller), 'if'), Mac.condition(job));
	const retained = uploadInAction ? '${{ always() }}' : Mac.condition(job, 'always()');
	const check = (step, artifact) => {
		assert.match(step, /set -euo pipefail/);
		assert.ok(step.includes('2>&1 | tee "$RUNNER_TEMP/' + transcript + '"'));
		assert.equal(pipeline.stepField(artifact, 'if'), retained);
		assert.ok(artifact.includes('${{ runner.temp }}/' + transcript));
	};
	check(build, upload);
	assert.throws(() => check(build.replace('2>&1 | tee', '| tee'), upload));
	assert.throws(() => check(build.replace('set -euo pipefail', 'set -eu'), upload));
	assert.throws(() => check(build, upload.replace('if: ' + retained, 'if: success()')));
	assert.throws(() =>
		check(
			build,
			upload.replace('${{ runner.temp }}/' + transcript, '${{ runner.temp }}/missing.log')
		)
	);
}
assert.ok(
	pipeline
		.step(managedOllamaNative, 'Retain actual native producer, catalogue and receiving evidence')
		.includes('receiving/*/native-receiving.json')
);
assert.doesNotMatch(
	pipeline.step(
		managedOllamaNative,
		'Retain actual native producer, catalogue and receiving evidence'
	),
	/include-hidden-files: true/
);
console.log(
	'[OK] Five actual native compiler/build transcripts remain available on failure; 20 independent retention mutations rejected.'
);

// Exercise actual record/read admission functions with portable literal data.
{
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-cold-verdict-'));
	const previousSha = process.env.GITHUB_SHA;
	const previousRunner = process.env.MACOS_STAGE_RUNNER;
	try {
		process.env.GITHUB_SHA = 'a'.repeat(40);
		const source = path.join(directory, 'receipt.json');
		const output = path.join(directory, 'cold-bootstrap-evidence.json');
		// The record names the runner of the cell that received it, never a guess.
		fs.writeFileSync(source, JSON.stringify(coldBootstrapRecord().receipt));
		for (const runner of [undefined, '', 'ubuntu-latest', 'macos-14'])
			assert.throws(() => {
				if (runner === undefined) delete process.env.MACOS_STAGE_RUNNER;
				else process.env.MACOS_STAGE_RUNNER = runner;
				recordColdMac(source, output);
			}, /foreign runner/);
		assert.equal(fs.existsSync(output), false, 'A foreign runner publishes no cold evidence');
		process.env.MACOS_STAGE_RUNNER = 'macos-latest';
		recordColdMac(source, output);
		assert.deepEqual(readColdBootstrapEvidence(directory), [
			{ ...coldBootstrapRecord(), runner: 'macos-latest' }
		]);
		fs.rmSync(output);
		process.env.MACOS_STAGE_RUNNER = 'macos-15';
		const rejected = coldBootstrapRecord().receipt;
		rejected.caller.python_resolver = 'forced missing Python adapter';
		fs.writeFileSync(source, JSON.stringify(rejected));
		assert.throws(() => recordColdMac(source, output));
		assert.equal(
			fs.existsSync(output),
			false,
			'A fake missing-Python selection must publish no evidence'
		);
		fs.writeFileSync(source, JSON.stringify(coldBootstrapRecord().receipt));
		recordColdMac(source, output);
		assert.deepEqual(readColdBootstrapEvidence(directory), [coldBootstrapRecord()]);
		assert.deepEqual(require('./desktop-ci-evidence.cjs').readEvidence(directory), []);
		const duplicate = path.join(directory, 'other-artifact');
		fs.mkdirSync(duplicate);
		fs.copyFileSync(output, path.join(duplicate, 'cold-bootstrap-evidence.json'));
		assert.throws(() =>
			verifyColdBootstrapRecords(readColdBootstrapEvidence(directory), 'a'.repeat(40), COLD_RUNNERS)
		);
	} finally {
		if (previousSha === undefined) delete process.env.GITHUB_SHA;
		else process.env.GITHUB_SHA = previousSha;
		if (previousRunner === undefined) delete process.env.MACOS_STAGE_RUNNER;
		else process.env.MACOS_STAGE_RUNNER = previousRunner;
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

// Surface actual SDK compiler/test refusal before fetching and building Go.
{
	const body = Mac.body(
		pipeline.file(`${repoPaths.rel('github.workflows')}/ci-macos.yml`),
		'managed-ollama-native'
	);
	const compile = pipeline.step(body, 'Build the actual launcher native transport roles');
	const listener = pipeline.step(
		body,
		'Qualify actual SDK accepted-owner and deadline XCTest controls'
	);
	// The clean build runs in its own cell; this cell admits it after its own SDK checks.
	const producer = pipeline.step(
		body,
		'Receive and admit the clean native source asset from its build cell'
	);
	assert.ok(body.indexOf(compile) < body.indexOf(listener));
	assert.ok(body.indexOf(listener) < body.indexOf(producer));
	assert.match(listener, /tests\? skipped/);
	// The launcher build stays with the Intel runtime cell, the SDK cohort with its XCTest cell.
	for (const [name, skipped] of [
		['Retain independent native launcher compiler diagnostics', 'xctest'],
		['Retain independent native SDK XCTest diagnostics', 'runtime']
	]) {
		const upload = pipeline.step(body, name);
		assert.equal(
			pipeline.stepField(upload, 'if'),
			Mac.condition('managed-ollama-native', `\${{ always() && matrix.scenario != '${skipped}' }}`)
		);
		assert.ok(body.indexOf(upload) < body.indexOf(producer));
	}
}
// The Apple-silicon managed native lot once failed cloning Sparkle while Intel
// resolved it. The launcher build resolves first through a bounded retry: three
// attempts at most, each failure reported, and the lot red after the third.
{
	const body = Mac.body(
		pipeline.file(`${repoPaths.rel('github.workflows')}/ci-macos.yml`),
		'managed-ollama-native'
	);
	const compile = pipeline.step(body, 'Build the actual launcher native transport roles');
	const resolve = `bash ${repoPaths.rel('tools.ci')}/runner/swiftpm-resolve.sh ${repoPaths.rel('ergoptia.macos')}/launcher "$ERGOPTI_OLLAMA_BUILD_ROOT/swift"`;
	assert.ok(compile.includes(resolve), 'the launcher build resolves through the bounded retry');
	assert.ok(
		compile.indexOf(resolve) < compile.indexOf('swift build -c release'),
		'the dependencies are resolved before the build reads them'
	);
	assert.doesNotMatch(
		compile,
		/swiftpm-resolve\.sh[^\n]*\|\|/,
		'a failed resolve is never swallowed'
	);
	const script = path.join(pipeline.ROOT, `${repoPaths.rel('tools.ci')}/runner/swiftpm-resolve.sh`);
	const source = fs.readFileSync(script, 'utf8');
	assert.match(source, /^MAX_ATTEMPTS=3$/m, 'the retry is bounded to three attempts');
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-swiftpm-resolve-'));
	try {
		const bin = path.join(owned, 'bin');
		fs.mkdirSync(bin);
		const calls = path.join(owned, 'calls.txt');
		// A fake swift that fails a given number of times, and a sleep that only records.
		fs.writeFileSync(
			path.join(bin, 'swift'),
			'#!/usr/bin/env bash\necho "swift $*" >> "$CALLS"\n' +
				'n=$(grep -c "^swift " "$CALLS")\n[ "$n" -gt "$FAILURES" ] || exit 7\n',
			{ mode: 0o755 }
		);
		fs.writeFileSync(
			path.join(bin, 'sleep'),
			'#!/usr/bin/env bash\necho "sleep $*" >> "$CALLS"\n',
			{
				mode: 0o755
			}
		);
		// The fakes go first in bash's own PATH. Git for Windows' bash puts its
		// /usr/bin ahead of a directory prepended to the Windows PATH, so the real
		// sleep ran there: three attempts slept 40 s and logged no delay.
		const fakeFirst =
			'FAKE="$FAKE_BIN"; if command -v cygpath >/dev/null 2>&1; then FAKE="$(cygpath -u "$FAKE_BIN")"; fi; ' +
			'PATH="$FAKE:$PATH"; ';
		const spawnFake = (command, args, failures) =>
			require('node:child_process').spawnSync(
				require('../lib/host/git-bash.cjs').bashExecutable(),
				['--noprofile', '--norc', '-c', fakeFirst + command, ...args],
				{
					encoding: 'utf8',
					env: { ...process.env, FAKE_BIN: bin, CALLS: calls, FAILURES: String(failures) }
				}
			);
		const resolved = spawnFake(
			'for tool in swift sleep; do [ "$(command -v "$tool")" = "$FAKE/$tool" ] && echo "$tool fake" || echo "$tool real"; done',
			[],
			0
		);
		assert.equal(resolved.status, 0, resolved.stderr);
		assert.deepEqual(
			resolved.stdout.trim().split(/\r?\n/),
			['swift fake', 'sleep fake'],
			'the script under test runs the fake swift and sleep on every OS, never the real sleep'
		);
		const run = (failures) => {
			fs.rmSync(calls, { force: true });
			fs.writeFileSync(calls, '');
			const result = spawnFake(
				'exec "$BASH" "$0" "$@"',
				[script, owned, path.join(owned, 'scratch')],
				failures
			);
			const log = fs.readFileSync(calls, 'utf8').trim().split('\n').filter(Boolean);
			return { status: result.status, out: result.stdout, log };
		};
		const first = run(0);
		assert.equal(first.status, 0);
		assert.deepEqual(first.log, [
			'swift package resolve --package-path ' +
				owned +
				' --scratch-path ' +
				path.join(owned, 'scratch')
		]);
		const second = run(1);
		assert.equal(second.status, 0, 'one transient refusal is retried');
		assert.equal(second.log.filter((line) => line.startsWith('swift ')).length, 2);
		assert.match(second.out, /::warning::SwiftPM resolve attempt 1\/3 failed with status 7/);
		const exhausted = run(3);
		assert.equal(exhausted.status, 7, 'the third failure turns the lot red with its status');
		assert.equal(
			exhausted.log.filter((line) => line.startsWith('swift ')).length,
			3,
			'never a fourth attempt'
		);
		assert.equal(
			exhausted.log.filter((line) => line.startsWith('sleep ')).length,
			2,
			'a delay between attempts'
		);
		assert.match(exhausted.out, /::warning::SwiftPM resolve attempt 2\/3 failed/);
		assert.match(exhausted.out, /::error::SwiftPM resolve attempt 3\/3 failed with status 7/);
		const lasting = run(100);
		assert.equal(
			lasting.log.filter((line) => line.startsWith('swift ')).length,
			3,
			'a lasting refusal stops at three'
		);
	} finally {
		fs.rmSync(owned, { recursive: true, force: true });
	}
	console.log(
		'[OK] The managed native launcher resolve retries at most three times and fails red after the third.'
	);
}
// The launcher-native lot once failed its full XCTest run because SwiftPM
// refetched Sparkle from github.com despite an exact cache hit. Every lot that
// builds into the shared scratch path on a push resolves through the bounded
// retry first; the manual item 36 diagnostic keeps its frozen nine steps.
{
	const workflow = pipeline.file(`${repoPaths.rel('github.workflows')}/ci-macos.yml`);
	const resolve = `run: bash ${repoPaths.rel('tools.ci')}/runner/swiftpm-resolve.sh ${repoPaths.rel('ergoptia.macos')}/launcher "$RUNNER_TEMP/swift-launcher-ci"`;
	const swift =
		/\bswift (?:test|build)\b[^\n]*(?:\\\n[^\n]*)*--scratch-path "\$RUNNER_TEMP\/swift-launcher-ci"/g;
	// The package job runs no role matrix, so its whole job body is the lot.
	const lots = [
		['launcher-native', Mac.body(workflow, 'launcher-native')],
		['package-macos', pipeline.job('package-macos')]
	];
	for (const [role, body] of lots) {
		const step = pipeline.step(body, 'Resolve SwiftPM dependencies');
		assert.ok(step.includes(resolve), role + ' resolves through the bounded retry');
		const uses = [...body.matchAll(swift)].map((match) => match.index);
		assert.ok(uses.length > 0, role + ' builds into the shared scratch path');
		for (const index of uses)
			assert.ok(body.indexOf(step) < index, role + ' resolves before its first Swift command');
	}
	console.log(
		'[OK] Every shared-scratch launcher lot resolves SwiftPM through the bounded retry first.'
	);
}
// The new producer reads actual package/evidence files and appends only its own
// admitted observation. Every failed attempt must preserve the fresh record.
{
	const owned = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-upgrade-producer-'));
	const oldSha = process.env.GITHUB_SHA;
	try {
		process.env.GITHUB_SHA = 'a'.repeat(40);
		const executable = path.join(owned, 'Ergoptia.exe');
		fs.writeFileSync(executable, 'independent downloaded package bytes');
		const digest = crypto.createHash('sha256').update(fs.readFileSync(executable)).digest('hex');
		const native = windowsStartup();
		native.executable = executable;
		native.receipt.executable = executable;
		native.launched_sha256 = digest;
		const observation = path.join(owned, 'fresh.json');
		const output = path.join(owned, 'evidence.json');
		const upgradeFile = path.join(owned, 'upgrade.json');
		fs.writeFileSync(
			observation,
			JSON.stringify({
				marker_seen: true,
				crashed_early: false,
				marker_seconds: 1,
				native_startup: native
			})
		);
		recordWindows(observation, executable, output);
		const fresh = fs.readFileSync(output, 'utf8');
		const healthy = healthyUpgrade('a'.repeat(40), digest);
		for (const launch of healthy.launches) {
			launch.native_startup.executable = executable;
			launch.native_startup.receipt.executable = executable;
			launch.full_save.executable = executable;
		}
		for (const mutate of [
			(s) => {
				delete s.prior_install;
			},
			(s) => {
				delete s.prior_install.native_profile_before_edit;
			},
			(s) => {
				delete s.prior_install.installed_user_edit;
			},
			(s) => {
				s.prior_install.installed_user_edit.after_sha256 = '0'.repeat(64);
			},
			(s) => {
				s.prior_install.installed_user_edit.untouched_after_sha256 = '0'.repeat(64);
			},
			(s) => {
				s.prior_install.package_sha256 = digest;
			},
			(s) => {
				s.launches[0].full_save.committed = 0;
			},
			(s) => {
				s.launches[0].tree_closed = false;
			},
			(s) => {
				s.launches[1].saved_profile.preserved_records = 4;
			},
			(s) => {
				s.launches[1].native_startup.nonce = native.nonce;
				s.launches[1].native_startup.receipt.nonce = native.nonce;
				s.launches[1].full_save.nonce = native.nonce;
			}
		]) {
			const refused = structuredClone(healthy);
			mutate(refused);
			fs.writeFileSync(upgradeFile, JSON.stringify(refused));
			assert.throws(() => recordWindowsUpgrade(upgradeFile, executable, output));
			assert.equal(fs.readFileSync(output, 'utf8'), fresh, 'refusal retains original fresh bytes');
		}
		fs.writeFileSync(upgradeFile, JSON.stringify(healthy));
		recordWindowsUpgrade(upgradeFile, executable, output);
		const admitted = JSON.parse(fs.readFileSync(output, 'utf8'));
		assert.deepEqual(admitted.compiled_upgrade, healthy);
		delete admitted.compiled_upgrade;
		assert.deepEqual(admitted, JSON.parse(fresh), 'producer preserves the original startup record');
		const complete = fs.readFileSync(output, 'utf8');
		assert.throws(() => recordWindowsUpgrade(upgradeFile, executable, output), /already owned/);
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			complete,
			'duplicate publication cannot alter admitted bytes'
		);
	} finally {
		if (oldSha === undefined) delete process.env.GITHUB_SHA;
		else process.env.GITHUB_SHA = oldSha;
		fs.rmSync(owned, { recursive: true });
	}
}
console.log(
	`Compiled upgrade admission controls: ${runContractCases(verifyWindowsStartup)} passed (Win32 unexecuted); 8 producer controls passed.`
);
console.log(
	`Installed-user boundary controls: ${runBoundaryCases(verifyWindowsStartup)} plus 4 additional producer refusals passed.`
);

// Portable source ordering complements the unrun actual Win32 lifecycle. The
// edit must not run against a fresh fixture or a still-owned historical process.
{
	const source = fs.readFileSync(path.join(__dirname, 'run-compiled-save-upgrade.ps1'), 'utf8');
	const ordered = [
		"$priorNative = Invoke-OwnedBoot $priorExe 'prior'",
		'$priorLogs = @(Read-StartupLogs)',
		'foreach ($asset in $contract.extracted_assets)',
		"$state.failure = 'installed_user_edit'",
		'if (!$priorNative.tree_closed -or !$state.cleanup_acknowledged',
		'prepare-installed-user-profile $configFile',
		'$priorProfileFile =',
		'native_profile_before_edit = (Get-Content',
		'installed_user_edit = (Get-Content',
		"$env:ERGOPTI_STARTUP_SMOKE_FULL_SAVE = '1'"
	];
	const accepts = (text) => {
		const offsets = ordered.map((term) => text.indexOf(term));
		return offsets.every(
			(offset, index) => offset >= 0 && (index === 0 || offset > offsets[index - 1])
		);
	};
	assert.ok(
		accepts(source),
		'actual driver edits only the admitted, retired old installed source before current boot'
	);
	for (const term of ordered) {
		assert.ok(
			!accepts(source.replace(term, 'REMOVED_BOUNDARY_CONTROL')),
			'producer order gate retains ' + term
		);
	}
	const command = 'prepare-installed-user-profile $configFile';
	const reordered = command + '\n' + source.replace(command, 'REMOVED_BOUNDARY_CONTROL');
	assert.ok(
		!accepts(reordered),
		'an early fresh-profile edit cannot stand in for the installed upgrade boundary'
	);
}

// Items 13/35: every field the guardian collector proves is required, and the
// record is written only from an admitted receipt of a canonical lot.
{
	const {
		verifyGuardianReceipt,
		recordGuardianMac,
		readGuardianEvidence
	} = require('./desktop-ci-evidence.cjs');
	verifyGuardianReceipt(guardianReceipt());
	const refuses = (mutate) => {
		const receipt = guardianReceipt();
		mutate(receipt);
		assert.throws(() => verifyGuardianReceipt(receipt));
	};
	for (const field of Object.keys(guardianReceipt()).filter(
		(field) => field !== 'full_git_bootstrap_verified'
	))
		refuses((receipt) => delete receipt[field]);
	for (const verb of ['rejected', 'rejected_unregister'])
		refuses((receipt) => (receipt[verb].exit = 0));
	for (const verb of ['registered', 'observed', 'repeated', 'unregistered', 'repeated_unregister'])
		refuses((receipt) => (receipt[verb].exit = 1));
	refuses((receipt) => (receipt.observed.stdout = 'absent\n'));
	refuses((receipt) => (receipt.unregistered.stdout = ''));
	refuses((receipt) => (receipt.job_status_after_rejected_unregister = 113));
	refuses((receipt) => (receipt.initial_job_status = 0));
	refuses((receipt) => (receipt.job_status_after_unregister = 0));
	refuses((receipt) => (receipt.job_status_after_repeated_unregister = 0));
	refuses((receipt) => (receipt.final_job_status = 0));
	refuses((receipt) => (receipt.unregistration_verified = false));
	refuses((receipt) => (receipt.job_absent_after_cleanup = false));
	refuses((receipt) => receipt.cleanup_errors.push('Owned guardian safety bootout was refused'));
	refuses((receipt) => (receipt.primary_error = 'Invalid helper identity caused registration'));

	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'guardian-evidence-'));
	const saved = { sha: process.env.GITHUB_SHA, runner: process.env.MATRIX_RUNNER };
	try {
		process.env.GITHUB_SHA = 'a'.repeat(40);
		process.env.MATRIX_RUNNER = 'macos-15';
		const source = path.join(directory, 'receipt.json');
		fs.writeFileSync(source, JSON.stringify(guardianReceipt()));
		const lotDirectory = path.join(directory, 'launch-gate', 'guardian-acceptance');
		fs.mkdirSync(lotDirectory, { recursive: true });
		const output = path.join(lotDirectory, 'guardian-evidence.json');
		recordGuardianMac(source, 'clean', output);
		assert.deepEqual(readGuardianEvidence(directory), [guardianRecord()]);
		// A second record of the same lot, a non-canonical lot or a failed receipt is refused.
		assert.throws(() => recordGuardianMac(source, 'clean', output));
		assert.throws(() => recordGuardianMac(source, 'Clean', path.join(directory, 'other.json')));
		const failed = guardianReceipt();
		failed.cleanup_errors = ['Owned guardian absence after cleanup was not confirmed'];
		fs.writeFileSync(source, JSON.stringify(failed));
		assert.throws(() => recordGuardianMac(source, 'upgraded', path.join(directory, 'failed.json')));
		assert.equal(fs.existsSync(path.join(directory, 'failed.json')), false);
	} finally {
		for (const [key, name] of [
			['sha', 'GITHUB_SHA'],
			['runner', 'MATRIX_RUNNER']
		])
			if (saved[key] === undefined) delete process.env[name];
			else process.env[name] = saved[key];
		fs.rmSync(directory, { recursive: true, force: true });
	}
}

require('./test-macos-stage-roles.cjs');
