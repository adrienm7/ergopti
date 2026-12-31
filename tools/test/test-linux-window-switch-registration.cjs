// tools/test/test-linux-window-switch-registration.cjs

/**
 * ==============================================================================
 * MODULE: Native Linux Window Gate Registration
 * DESCRIPTION:
 * Reads actual npm/planner/CI owners and causally removes required declarations.
 * Native execution is separate from JS drift checks. Its measured receipt must
 * include dispatcher routing; missing, undersized or foreign-SHA evidence fails.
 * ==============================================================================
 */

'use strict';
const { REPO_ROOT: ROOT, expand: repoPath, abs: repoAbs } = require('#paths');
const { matching } = require('../lib/path_pattern.cjs');
const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { MANIFEST_DEPENDENCIES } = require('./lib/manifest-fixture.cjs');
const { PLANNER_DEPENDENCIES, seedFeatureFolders } = require('./lib/planner-fixture.cjs');
const LinuxE2E = require('./fixtures/linux-e2e-shards.cjs');
const { readSpelled, spelled } = require('./lib/spelled-paths.cjs');
/** Admit exactly one literal Node owner, retaining the declared command token. */
function ownsCheck(inventory, file, command = 'node') {
	const checks = inventory.checks.filter((check) => check.args.includes(file));
	return (
		checks.length === 1 &&
		checks[0].cmd === command &&
		checks[0].args.length === 1 &&
		checks[0].args[0] === file &&
		!checks[0].platforms
	);
}

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Pipeline = require('./ci-pipeline.cjs');
const { EventEmitter } = require('node:events');
const vm = require('node:vm');
const { createRequire } = require('node:module');
const { verifyAggregate } = require('./linux-ci-evidence.cjs');
const { run } = require('./run-linux-window-switch-receipts.cjs');
const { spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const { pythonExecutable } = require('../lib/host/python.cjs');

const NATIVE = repoPath('{tools.test}/run-linux-window-switch-receipts.cjs');
const CONTRACT = repoPath('{tools.test}/test-linux-window-switch-registration.cjs');
const SOURCES = [
	repoPath('{ergoptia.linux}/shortcuts/adapters/window_switch.lua'),
	repoPath('{ergoptia.linux}/shortcuts/adapters/window_switch_worker.lua'),
	repoPath('{ergoptia.linux}/core/process/adapters/program_runner.lua'),
	repoPath('{ergoptia.linux}/core/lifecycle/engine/libuv_process_group.lua'),
	repoPath('{ergoptia.linux}/core/lifecycle/engine/shutdown/libuv_exit.lua'),
	repoPath('{ergoptia.linux}/gestures/engine/manager.lua'),
	repoPath('{ergoptia.linux}/ergopti_hotstrings.lua'),
	repoPath('{ergoptia.shared}/core/lifecycle/engine/native_worker_owner.lua'),
	repoPath('{ergoptia.shared}/core/ui/engine/cursor_window_policy.lua'),
	repoPath('{ergoptia.shared}/shortcuts/data/actions/actions.toml'),
	repoPath('{ergoptia.linux}/_generated/action_catalogue.lua'),
	repoPath('{ergoptia.shared}/shortcuts/engine/actions/catalogue.lua'),
	repoPath('{ergoptia.shared}/shortcuts/engine/actions/catalogue_data.lua'),
	repoPath('{ergoptia.linux}/_generated/gesture_emit_actions.lua'),
	repoPath('{ergoptia.linux}/tests/hardware/core/run_window_switch_receipts.py'),
	repoPath('{ergoptia.linux}/tests/hardware/core/run_window_switch_operation.lua'),
	NATIVE,
	repoPath('{github.workflows}/ci-linux.yml'),
	repoPath('{github}/linux-ci-coverage.json'),
	repoPath('{ergoptia.linux}/tests/hardware/core/native_fixture_family.py'),
	repoPath('{ergoptia.linux}/tests/hardware/core/run_native_fixture_family_receipts.py')
];
const COUNT_LINE =
	'window_switch_assertions=$(sed -n \'s/^Native window receipts: \\([0-9][0-9]*\\) passed, 0 failed, 0 skipped$/\\1/p\' "$RUNNER_TEMP/linux-window-switch.log" | tail -1)';

const FAMILY_COUNT_LINE =
	'native_family_assertions=$(sed -n \'s/^Native fixture family receipts: \\([0-9][0-9]*\\) passed, 0 failed, 0 skipped$/\\1/p\' "$RUNNER_TEMP/linux-window-switch.log" | tail -1)';

/** Inspects the real declarations without running any native or JS suite. */
function validate(root) {
	const read = (relative) => readSpelled(path.join(root, relative));
	const scripts = JSON.parse(read('package.json')).scripts;
	assert.equal(scripts['test:linux:window-switch'], `node ./${NATIVE}`, 'native npm declaration');
	assert.equal(
		scripts['test:linux-window-switch-registration'],
		`node ./${CONTRACT}`,
		'static npm declaration'
	);
	const plannerPath = path.join(root, repoPath('{tools.test}/verify-change.cjs'));
	delete require.cache[require.resolve(plannerPath)];
	const planner = require(plannerPath);
	assert.equal(
		planner.GATE_COMMANDS['linux-window-switch']?.npm,
		'test:linux:window-switch',
		'native planner command'
	);
	for (const source of SOURCES)
		assert(
			planner.selectGates([source]).has('linux-window-switch'),
			`${source}: native planner selection`
		);
	assert.equal(
		planner.GATE_COMMANDS['linux-window-switch']?.platform,
		'linux',
		'native platform classification'
	);
	const native = read(NATIVE);
	assert(
		native.includes("args: ['tests/hardware/core/run_native_fixture_family_receipts.py']"),
		'forced native family cleanup is mandatory'
	);
	assert(
		native.includes("'tests/hardware/core/native_fixture_family.py'"),
		'exact family supervisor is mandatory'
	);
	assert(
		native.includes("['tests/hardware/core/run_window_switch_receipts.py', '--require-routing']"),
		'native wrapper requires actual dispatcher routing'
	);
	const pipeline = Pipeline.open(root);
	const job = pipeline.job('e2e-linux');
	const step = Pipeline.step(job, 'Qualify actual cursor-display window switching');
	assert.equal(
		Pipeline.stepField(step, 'if'),
		LinuxE2E.condition('Qualify actual cursor-display window switching', '${{ !cancelled() }}'),
		'native step must run unless cancelled'
	);
	assert.equal(
		Pipeline.stepField(step, 'continue-on-error'),
		null,
		'native errors cannot be forgiven'
	);
	assert.equal(Pipeline.stepField(step, 'timeout-minutes'), '4', 'native step is bounded');
	const command = Pipeline.stepField(step, 'run');
	assert.match(command, /set -euo pipefail/);
	const apt = (line) =>
		matching`^sudo python3 "\$GITHUB_WORKSPACE/{tools.ci}/runner/ubuntu_apt\.py" `.test(line);
	assert.equal(
		Pipeline.runOf(step).filter(apt).length,
		0,
		'the native step spends its budget on the test, not on downloads'
	);
	const install = Pipeline.step(job, 'Install window-switch prerequisites');
	assert.equal(
		Pipeline.stepField(install, 'if'),
		LinuxE2E.condition('Install window-switch prerequisites', '${{ !cancelled() }}'),
		'the prerequisites install unless cancelled'
	);
	assert.equal(Pipeline.stepField(install, 'timeout-minutes'), '20', 'the install is bounded');
	const acquisitions = Pipeline.runOf(install).filter(apt);
	assert.equal(acquisitions.length, 1, 'the native prerequisites use one signed archive owner');
	const packages = acquisitions[0];
	for (const prerequisite of [
		'luajit',
		'lua-luv',
		'python3',
		'xvfb',
		'openbox',
		'xdotool',
		'wmctrl',
		'x11-utils',
		'x11-xserver-utils',
		'coreutils',
		'xfonts-base'
	])
		assert(packages.split(/\s+/).includes(prerequisite), `${prerequisite}: native prerequisite`);
	assert.match(
		command,
		/npm run test:linux:window-switch \| tee "\$RUNNER_TEMP\/linux-window-switch\.log"/
	);
	assert.doesNotMatch(command, /\|\| true|continue-on-error|exit 0/);
	const record = Pipeline.runOf(Pipeline.step(job, 'Record mandatory E2E evidence'));
	assert(record.includes(COUNT_LINE), 'native count must come from successful zero-skip output');
	assert(
		record.some((line) =>
			line.includes('--subject "window-switch-receipts=$window_switch_assertions"')
		),
		'measured native subject'
	);
	assert(
		record.includes(FAMILY_COUNT_LINE),
		'native family count comes from successful zero-skip output'
	);
	assert(
		record.some((line) =>
			line.includes('--subject "native-fixture-family=$native_family_assertions"')
		),
		'measured native family subject'
	);
	const manifest = JSON.parse(read(repoPath('{github}/linux-ci-coverage.json')));
	assert.equal(
		manifest.jobs['e2e-linux'].subjects['native-fixture-family'],
		5,
		'actual native family assertion floor'
	);
	assert.equal(manifest.jobs['e2e-linux'].classification, 'mandatory');
	assert.equal(
		manifest.jobs['e2e-linux'].subjects['window-switch-receipts'],
		34,
		'native assertion floor includes actual routing'
	);
	assert(ownsCheck(loadInventory(root), CONTRACT), 'static registration belongs to JS suite');
	assert(
		read(repoPath('{tools.test}/test-npm-aliases-match-the-suite.cjs')).includes(`'${NATIVE}',`),
		'native execution has a separate owner'
	);
}

/** Supplies complete independent evidence to the existing Linux verdict. */
function evidenceContract() {
	const manifest = JSON.parse(fs.readFileSync(repoAbs('github', 'linux-ci-coverage.json'), 'utf8'));
	const expectedSha = '111-native-evidence-fixture';
	function inputs() {
		const needs = {},
			evidence = [];
		for (const [job, contract] of Object.entries(manifest.jobs)) {
			needs[job] = { result: 'success' };
			// A sharded job delivers one document per matrix row.
			for (const shard of contract.shards ?? [null])
				evidence.push({
					schema_version: 1,
					job,
					...(shard === null ? {} : { shard }),
					sha: expectedSha,
					architecture: 'x86_64',
					distro: 'owned fixture',
					session: 'virtual X11',
					interpreter: 'LuaJIT',
					subjects:
						shard === null
							? { ...contract.subjects }
							: Object.fromEntries(
									// A unit row records its own group subject, unit-<group>.
									(job === 'test-linux'
										? ['unit-' + shard]
										: (contract.shard_subjects?.[shard] ?? LinuxE2E.fixture.subjects[shard])
									).map((subject) => [subject, contract.subjects[subject]])
								)
				});
		}
		return { manifest, expectedSha, needs, evidence };
	}
	verifyAggregate(inputs());
	for (const [mutate, refusal] of [
		[
			(input) => {
				delete input.evidence.find(
					(row) => row.job === 'e2e-linux' && 'window-switch-receipts' in row.subjects
				).subjects['window-switch-receipts'];
			},
			/has no evidence for window-switch-receipts/
		],
		[
			(input) => {
				input.evidence.find(
					(row) => row.job === 'e2e-linux' && 'window-switch-receipts' in row.subjects
				).subjects['window-switch-receipts'] = 33;
			},
			/window-switch-receipts recorded 33 assertion/
		],
		[
			(input) => {
				input.evidence.find(
					(row) => row.job === 'e2e-linux' && 'window-switch-receipts' in row.subjects
				).sha = 'foreign';
			},
			/expected/
		],
		[
			(input) => {
				delete input.evidence.find(
					(row) => row.job === 'e2e-linux' && 'window-switch-receipts' in row.subjects
				).subjects['native-fixture-family'];
			},
			/has no evidence for native-fixture-family/
		],
		[
			(input) => {
				input.evidence.find(
					(row) => row.job === 'e2e-linux' && 'window-switch-receipts' in row.subjects
				).subjects['native-fixture-family'] = 4;
			},
			/native-fixture-family recorded 4 assertion/
		],
		[
			(input) => {
				input.needs['e2e-linux'].result = 'skipped';
			},
			/mandatory job e2e-linux concluded skipped/
		]
	]) {
		const input = inputs();
		mutate(input);
		assert.throws(() => verifyAggregate(input), refusal);
	}
}

/** Controls accepted cancellation without creating native processes. */
async function acceptanceControl(mode) {
	const signals = new EventEmitter(),
		debts = new Map(),
		errors = [];
	let count = 0,
		accepted = 0,
		cancelled = false,
		closed = false;
	const status = mode === 'interrupt' ? 130 : mode === 'settled' ? 0 : 143;
	const result = await run({
		platform: 'linux',
		signals,
		debts,
		fixtures: [{ args: ['controlled-no-native'], timeout: 1 }],
		log() {},
		error: (e) => errors.push(e),
		spawnChild(_command, args) {
			const token = args[args.indexOf('--token') + 1];
			const child = new EventEmitter(),
				receipt = new EventEmitter();
			child.pid = 42001;
			child.stdio = [null, null, null, receipt];
			const frame = (stage, extra = {}) =>
				receipt.emit(
					'data',
					Buffer.from(
						JSON.stringify({ version: 1, token, supervisor: child.pid, stage, ...extra }) + '\n'
					)
				);
			function close(code, signal) {
				if (closed) return;
				closed = true;
				receipt.emit('end');
				child.emit('close', code, signal);
			}
			child.kill = () => {
				count++;
				if (mode === 'refused_false' && count === 1) return false;
				if (mode === 'refused_throw' && count === 1)
					throw Object.assign(new Error('controlled signal refusal'), { code: 'EPERM' });
				accepted++;
				if (accepted > 1 || mode === 'settled') {
					close(null, 'SIGTERM');
					return true;
				}
				setTimeout(() => {
					if (!closed)
						frame('settled', { status, acquired: 1, reaped: 1, closed: 1, namespace_absent: true });
				}, 65);
				setTimeout(() => close(status, null), 100);
				return true;
			};
			setImmediate(() => {
				frame('ready');
				if (mode === 'debt') {
					close(null, 'SIGTERM');
					return;
				}
				if (mode === 'settled') {
					frame('settled', {
						status: 0,
						acquired: 1,
						reaped: 1,
						closed: 1,
						namespace_absent: true
					});
					setTimeout(() => close(0, null), 60);
				}
				cancelled = true;
				signals.emit(mode === 'interrupt' ? 'SIGINT' : 'SIGTERM');
			});
			return child;
		}
	});
	if (mode === 'debt') {
		assert.equal(result, 1);
		assert.equal(debts.size, 1);
		assert.equal(count, 0);
		return;
	}
	assert.equal(result, status, mode + ': expected preserved exact exit');
	assert.equal(debts.size, 0, mode + ': physical terminal/EOF/close must settle');
	assert.equal(
		accepted,
		mode === 'settled' ? 0 : 1,
		mode + ': accepted cancellation sent more than once'
	);
	assert.equal(
		count,
		mode === 'settled' ? 0 : mode.startsWith('refused_') ? 2 : 1,
		mode + ': only refused delivery can retry'
	);
	assert(cancelled);
}

/** Runs causal registration mutations in private copies, never the checkout. */
async function main() {
	for (const mode of ['term', 'interrupt', 'refused_false', 'refused_throw', 'settled', 'debt'])
		await acceptanceControl(mode);
	validate(ROOT);
	evidenceContract();
	for (const platform of ['darwin', 'win32']) {
		const lines = [];
		assert.equal(
			await run({
				platform,
				spawnChild: () => assert.fail('foreign host cannot run native proof'),
				log: (line) => lines.push(line)
			}),
			0
		);
		assert(lines.some((line) => line.includes('[DEFERRED]')));
		assert(!lines.some((line) => line.includes('[OK]')));
	}
	const invocations = [];
	async function observe(mode, afterFirst = null) {
		const debts = new Map();
		const signals = new EventEmitter();
		const kills = [];
		const status = await run({
			debts,
			signals,
			platform: 'linux',
			log: () => {},
			error: () => {},
			spawnChild: (command, args, options) => {
				invocations.push([command, args, options]);
				const child = new EventEmitter();
				child.pid = 123456;
				const pipe = new EventEmitter();
				child.stdio = [null, null, null, pipe];
				child.kill = (kind) => {
					kills.push(kind);
					if (mode === 'signal-refused' && kills.length === 1) throw new Error('controlled EPERM');
					if (mode === 'signal-false' && kills.length === 1) return false;
					return true;
				};
				queueMicrotask(() => {
					const token = args[args.indexOf('--token') + 1];
					const frame = (stage) => ({
						version: 1,
						stage,
						token,
						supervisor: child.pid
					});
					if (['cancel-before-ready', 'signal-refused', 'signal-false'].includes(mode))
						signals.emit('SIGTERM');
					if (mode !== 'preflight-refused')
						pipe.emit('data', Buffer.from(JSON.stringify(frame('ready')) + '\n'));
					const status =
						mode === 'exit17'
							? 17
							: ['cancel-before-ready', 'signal-refused', 'signal-false'].includes(mode)
								? 143
								: mode === 'preflight-refused'
									? 1
									: 0;
					const terminal = {
						...frame('settled'),
						status,
						acquired: 5,
						reaped: 5,
						closed: 5,
						namespace_absent: true
					};
					if (mode === 'preflight-refused')
						Object.assign(terminal, {
							stage: 'refused',
							acquired: 0,
							reaped: 0,
							closed: 0
						});
					if (mode === 'foreign') terminal.token = 'foreign';
					if (mode === 'debt') terminal.reaped = 4;
					const finish = () => {
						if (mode !== 'missing-terminal')
							pipe.emit('data', Buffer.from(JSON.stringify(terminal) + '\n'));
						if (mode !== 'missing-eof') pipe.emit('end');
						if (mode === 'spawn-error') child.emit('error', new Error('missing prerequisites'));
						child.emit(
							'close',
							mode === 'signal' ? null : status,
							mode === 'signal' ? 'SIGKILL' : null
						);
					};
					if (['signal-refused', 'signal-false'].includes(mode)) setTimeout(finish, 65);
					else finish();
					if (afterFirst) signals.emit(afterFirst);
				});
				return child;
			}
		});
		assert.equal(signals.listenerCount('SIGTERM'), 0, 'owned signal handlers retire');
		assert.equal(signals.listenerCount('SIGINT'), 0, 'owned signal handlers retire');
		if (
			['missing-terminal', 'missing-eof', 'foreign', 'debt', 'signal', 'spawn-error'].includes(mode)
		) {
			assert.equal(debts.size, 1, 'lost positive owner retains explicit unresolved boundary');
			assert.equal([...debts.values()][0].positiveAdmission, true);
			assert.equal(
				await run({
					platform: 'linux',
					debts,
					spawnChild: () => assert.fail('unresolved family cannot admit successor'),
					log: () => {},
					error: () => {}
				}),
				1
			);
		} else
			assert.equal(
				debts.size,
				0,
				'physical proof or safe zero-acquisition refusal leaves no lost positive family'
			);
		return { status, kills };
	}
	for (const mode of [
		'missing-terminal',
		'missing-eof',
		'foreign',
		'debt',
		'signal',
		'spawn-error'
	])
		assert.equal((await observe(mode)).status, 1, `${mode}: missing physical receipt cannot pass`);
	assert.equal((await observe('exit17')).status, 17, 'real native failure retains its exit');
	assert.equal(
		(await observe('preflight-refused')).status,
		1,
		'unavailable native prerequisite remains red without positive-owner debt'
	);
	// A signal that arrives once the family fixture has settled, before the X11 one starts.
	for (const [kind, expected] of [
		['SIGINT', 130],
		['SIGTERM', 143]
	]) {
		const before = invocations.length;
		assert.equal((await observe('pass', kind)).status, expected, `${kind} between two fixtures`);
		assert.equal(invocations.length - before, 1, `${kind}: the next fixture never starts`);
	}
	const cancelled = await observe('cancel-before-ready');
	assert.equal(cancelled.status, 143);
	assert.deepEqual(
		cancelled.kills,
		['SIGTERM'],
		'cancellation waits for published native admission'
	);
	for (const mode of ['signal-refused', 'signal-false']) {
		const retry = await observe(mode);
		assert.equal(retry.status, 143);
		assert(retry.kills.length >= 2, 'refused exact-child signal retains owner and retries');
	}
	const first = invocations.length;
	assert.equal((await observe('pass')).status, 0);
	const calls = invocations.slice(first);
	assert.equal(calls.length, 2, 'family cleanup control and actual X11 fixture are mandatory');
	assert.equal(calls[0][0], 'python3');
	assert(calls[0][1].includes('tests/hardware/core/run_native_fixture_family_receipts.py'));
	assert(calls[1][1].includes('tests/hardware/core/run_window_switch_receipts.py'));
	assert(calls[1][1].includes('--require-routing'));
	assert(calls.every((call) => call[1][0] === 'tests/hardware/core/native_fixture_family.py'));
	assert.equal(calls[1][2].cwd, repoAbs('ergoptia.linux'));
	assert.deepEqual(calls[1][2].stdio, ['ignore', 'inherit', 'inherit', 'pipe']);
	assert(
		!('timeout' in calls[1][2]),
		'owner retains cancellation instead of blindly killing only its leader'
	);
	assert(calls[1][2].env.LUA_PATH.includes('../common/?.lua'));
	if (process.env.ERGOPTI_NATIVE_LUA_CPATH)
		assert.equal(calls[1][2].env.LUA_CPATH, process.env.ERGOPTI_NATIVE_LUA_CPATH);
	// Exercise the real planner CLI with native subprocesses replaced at its
	// process boundary. A deferred Linux gate must never be classified as pass.
	const source = repoAbs('tools.test', 'verify-change.cjs');
	const originalRequire = createRequire(source);
	const entry = { exports: {} };
	const lines = [],
		commands = [];
	let exit;
	// The one file the synthetic range changes.
	const changed = repoPath('{ergoptia.linux}/shortcuts/adapters/window_switch.lua');
	function load(name) {
		if (name === 'node:fs') return { ...fs, existsSync: () => false };
		// The planner's host guard probes the real host; this case pins planning only.
		if (name === './lib/host-toolchain.cjs') return { requireCiEquivalentHost() {} };
		// It reads real commits; this fixture's range names none.
		if (name === '../lint/check-mount-edits.cjs') return { rangeMismatches: () => [] };
		if (name === './lib/diff-text.cjs') return { diffTextReader: () => () => '' };
		if (name === './lib/nearest-ahk-tests.cjs') return { nearestAhkTests: (tests) => tests };
		// The range's changed paths, as Git's inventory reader returns them.
		if (name === '../lib/host/git-paths.cjs') return { gitPaths: () => [changed] };
		if (name === 'node:child_process')
			return {
				execFileSync: () => `${changed}\0`,
				spawnSync: (_command, args) => {
					commands.push(args[1]);
					return { status: 0 };
				}
			};
		return originalRequire(name);
	}
	load.main = entry;
	vm.runInNewContext(fs.readFileSync(source, 'utf8'), {
		require: load,
		module: entry,
		__dirname: path.dirname(source),
		process: {
			argv: ['node', source, '--range=fixture'],
			env: process.env,
			platform: 'win32',
			exit: (code) => {
				exit = code;
			}
		},
		console: {
			log: (line) => lines.push(String(line)),
			error: (line) => lines.push(String(line))
		}
	});
	assert.equal(exit, 0, 'existing explicit deferral remains nonblocking');
	assert(
		!commands.includes('test:linux:window-switch'),
		'foreign planner cannot execute Linux native proof'
	);
	assert(lines.some((line) => line.includes('native CI remains unexecuted')));
	assert(lines.some((line) => line.includes('deferred native validation remains unexecuted')));
	assert(!lines.some((line) => line === 'verify-change: every required gate passed.'));
	// A server that resets when its last client leaves lets each polling xprop
	// race Openbox's first connection; Openbox loses and exits (run 41282668228).
	assert(
		/"Xvfb",\s+"-noreset",/.test(
			readSpelled(repoAbs('ergoptia.linux', 'tests/hardware/core/run_window_switch_receipts.py'))
		),
		'the owned X server survives its polling clients'
	);
	const fixture = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-window-registration-'));
	let mutations = 0;
	try {
		for (const relative of [
			'package.json',
			repoPath('{github}/linux-ci-coverage.json'),
			repoPath('{tools.test}/verify-change.cjs'),
			...MANIFEST_DEPENDENCIES,
			...PLANNER_DEPENDENCIES,
			repoPath('{tools.test}/lib/host-toolchain.cjs'),
			repoPath('{tools.test}/validate-ahk-suite-manifest.cjs'),
			repoPath('{tools.test}/validate-ahk-e2e-manifest.cjs'),
			repoPath('{tools.test}/test-ahk-test-coverage.cjs'),
			require('../lib/repo-paths.cjs').rel('tools.lib', 'android-app.cjs'),
			require('../lib/repo-paths.cjs').rel('tools.lib', 'ios-app.cjs'),
			repoPath('{tools.lib}/drivers/script-source.cjs'),
			repoPath('{tools.lint}/format.cjs'),
			repoPath('{ergoptia.shared}/tests/corpus/hotstrings/matcher.cases.json'),
			repoPath('{tools.test}/run-js-suite.cjs'),
			repoPath('{tools.test}/test-npm-aliases-match-the-suite.cjs'),
			NATIVE
		]) {
			const target = path.join(fixture, relative);
			fs.mkdirSync(path.dirname(target), { recursive: true });
			fs.copyFileSync(path.join(ROOT, relative), target);
		}

		seedFeatureFolders(fixture);
		fs.cpSync(
			repoAbs('tools.test', 'features'),
			path.join(fixture, repoPath('{tools.test}/features')),
			{
				recursive: true
			}
		);
		fs.cpSync(repoAbs('github.workflows'), path.join(fixture, repoPath('{github.workflows}')), {
			recursive: true
		});
		// The pipeline loader inlines the composite actions the workflows run.
		const actionsRel = require('../lib/repo-paths.cjs').rel('github', 'actions');
		fs.cpSync(path.join(ROOT, actionsRel), path.join(fixture, actionsRel), {
			recursive: true
		});
		validate(fixture);
		for (const [relative, mutate, refusal] of [
			[
				'package.json',
				(source) => source.replace('"test:linux:window-switch":', '"removed-native-proof":'),
				/native npm declaration/
			],
			[
				'package.json',
				(source) =>
					source.replace('"test:linux-window-switch-registration":', '"removed-static-proof":'),
				/static npm declaration/
			],
			[
				repoPath('{tools.test}/verify-change.cjs'),
				(source) =>
					source.replace(
						/\s*'linux-window-switch': \{ npm: 'test:linux:window-switch', platform: 'linux' \},/,
						''
					),
				/native planner command/
			],
			[
				repoPath('{tools.test}/verify-change.cjs'),
				(source) => source.replace("gate: 'linux-window-switch'", "gate: 'removed-window-proof'"),
				/native planner selection/
			],
			[
				NATIVE,
				(source) => source.replace("'--require-routing'", "'--omitted-routing'"),
				/actual dispatcher routing/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'Qualify actual cursor-display window switching',
						'Removed window qualification'
					),
				/Qualify actual cursor-display/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'npm run test:linux:window-switch | tee',
						'echo omitted-native-proof | tee'
					),
				/test:linux:window-switch/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'Qualify actual cursor-display window switching\n        if: ' +
							LinuxE2E.condition(
								'Qualify actual cursor-display window switching',
								'${{ !cancelled() }}'
							),
						'Qualify actual cursor-display window switching\n        if: ${{ success() }}'
					),
				/native step must run/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'Qualify actual cursor-display window switching\n',
						'Qualify actual cursor-display window switching\n        continue-on-error: true\n'
					),
				/native errors cannot be forgiven/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) => source.replace('coreutils xfonts-base', 'coreutils'),
				/xfonts-base: native prerequisite/
			],

			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) => source.replace(COUNT_LINE, 'window_switch_assertions=34'),
				/native count must come/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) =>
					source.replace(
						'--subject "window-switch-receipts=$window_switch_assertions"',
						'--subject "window-switch-receipts=34"'
					),
				/measured native subject/
			],
			[
				repoPath('{github}/linux-ci-coverage.json'),
				(source) => source.replace('"native-fixture-family": 5', '"native-fixture-family": 4'),
				/native family assertion floor/
			],
			[
				repoPath('{github.workflows}/ci-linux.yml'),
				(source) => source.replace(FAMILY_COUNT_LINE, 'native_family_assertions=5'),
				/native family count comes/
			],
			[
				repoPath('{github}/linux-ci-coverage.json'),
				(source) => source.replace('"window-switch-receipts": 34', '"window-switch-receipts": 33'),
				/assertion floor/
			],
			[
				repoPath('{tools.test}/features/release-ci/suite.json'),
				(source) => {
					const data = require('../lib/repo-paths.cjs').expandData(JSON.parse(source));
					const checks = data.checks.filter((check) => check.args[0] === CONTRACT);
					assert.equal(checks.length, 1, 'mutation reaches the actual feature owner');
					checks[0].args = ['removed-registration-contract'];
					return JSON.stringify(data);
				},
				/static registration/
			],
			[
				repoPath('{tools.test}/test-npm-aliases-match-the-suite.cjs'),
				(source) => spelled(source).replace(`'${NATIVE}',`, ''),
				/separate owner/
			]
		]) {
			const target = path.join(fixture, relative);
			const original = fs.readFileSync(target, 'utf8');
			const changed = mutate(original);
			assert.notEqual(changed, original, 'each mutation must actually remove its declaration');
			fs.writeFileSync(target, changed);
			assert.throws(() => validate(fixture), refusal);
			fs.writeFileSync(target, original);
			mutations++;
		}
		validate(fixture);
	} finally {
		fs.rmSync(fixture, { recursive: true, force: true });
	}
	console.log(
		`PASS: Native Linux window gate registration; ${mutations} causal declaration removals refused.`
	);
}

/** Run only AST-selected Python diagnostic controls, outside the real native fixture registry. */
function portableDiagnosticControls() {
	const python = pythonExecutable();
	const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-window-diagnostic-controls-'));
	const source = repoAbs('ergoptia.linux', 'tests/hardware/core/run_window_switch_receipts.py');
	const sourceHash = () =>
		crypto.createHash('sha256').update(fs.readFileSync(source)).digest('hex');
	try {
		const expectedHash = sourceHash();
		for (const [filename, count] of [
			['test_window_setup_failure_diagnostics.py', 6],
			['test_window_cleanup_exception_precedence.py', 4]
		]) {
			const script = path.join(path.dirname(source), filename);
			const output = path.join(directory, filename + '.json');
			const result = spawnSync(
				python,
				['-I', '-B', script, '--source', source, '--receipt', output],
				{
					cwd: ROOT,
					encoding: 'utf8',
					stdio: ['ignore', 'pipe', 'pipe'],
					shell: false,
					windowsHide: true,
					timeout: HANG_BOUND_MS,
					maxBuffer: 1024 * 1024
				}
			);
			if (result.stdout) process.stdout.write(result.stdout);
			if (result.stderr) process.stderr.write(result.stderr);
			assert.equal(result.error, undefined, filename + ': Python control did not complete');
			assert.equal(result.signal, null, filename + ': Python control was interrupted');
			assert.equal(result.status, 0, filename + ': Python control failed');
			const receipt = JSON.parse(fs.readFileSync(output, 'utf8'));
			assert.equal(receipt.state, 'PASS', filename + ': successful receipt required');
			assert.equal(receipt.tests_run, count, filename + ': complete original control census');
			for (const field of ['failures', 'errors', 'skipped'])
				assert.equal(receipt[field], 0, filename + ': no ' + field + ' admitted');
			assert.equal(receipt.native_actor_executed, false, filename + ': pure controls only');
			assert.equal(receipt.selection.source_path, source, filename + ': exact source path');
			assert.equal(
				receipt.selection.source_sha256,
				expectedHash,
				filename + ': exact source bytes'
			);
			assert.equal(receipt.selection.production_module_imported, false);
			assert.equal(receipt.selection.production_main_executed, false);
			assert.equal(sourceHash(), expectedHash, filename + ': source changed during receiving');
		}
	} finally {
		fs.rmSync(directory, { recursive: true, force: true });
	}
	console.log('PASS: Linux window portable diagnostics; 6 setup and 4 cleanup controls.');
}

if (require.main === module)
	main()
		.then(portableDiagnosticControls)
		.catch((error) => {
			console.error(error);
			process.exitCode = 1;
		});
module.exports = { validate };
