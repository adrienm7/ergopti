// tools/test/test-verify-change-full-plan.cjs

/**
 * ==============================================================================
 * MODULE: Full Verification Plan Regression Tests
 * DESCRIPTION:
 * Runs the real planning CLI without executing any platform suite. Explicit
 * full audits must include the complete command inventory, while ordinary
 * verification remains scoped to the change.
 * ==============================================================================
 */

'use strict';

const { HANG_BOUND_MS } = require('./lib/hang-bound.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { spawnSync } = require('node:child_process');
const { GATE_COMMANDS, selectGates, selectPushGates } = require('./verify-change.cjs');

const root = path.resolve(__dirname, '../..');
const cli = path.join(__dirname, 'verify-change.cjs');

function plan(args) {
	const result = spawnSync(process.execPath, [cli, '--plan', '--range=HEAD..HEAD', ...args], {
		cwd: root,
		encoding: 'utf8',
		timeout: HANG_BOUND_MS
	});
	assert.ifError(result.error);
	assert.equal(result.status, 0, `${result.stdout}\n${result.stderr}`);
	assert(!result.stdout.includes('=== js ==='), 'planning must never execute a gate');
	return [...result.stdout.matchAll(/^   - ([\w-]+)/gm)].map((match) => match[1]);
}

const { run: runNativeSource } = require('./run-linux-xkb-source.cjs');
const nativeCalls = [];
for (const platform of ['darwin', 'win32']) {
	const logs = [];
	assert.equal(
		runNativeSource({
			platform,
			spawn: () => assert.fail('foreign hosts must defer'),
			log: (line) => logs.push(line)
		}),
		0
	);
	assert(
		logs.some((line) => line.includes('[DEFERRED]')),
		'foreign host cannot claim native Linux qualification'
	);
}
for (const result of [{ status: 2 }, { status: null }, { error: new Error('missing luajit') }]) {
	assert.notEqual(
		runNativeSource({
			platform: 'linux',
			spawn: (...args) => {
				nativeCalls.push(args);
				return result;
			},
			error: () => {}
		}),
		0,
		'Linux prerequisite and native fixture failures must remain blocking'
	);
}
const [command, arguments_, options] = nativeCalls[0];
assert.equal(command, 'luajit');
assert.deepEqual(arguments_, ['tests/hardware/layouts/run_xkb_source_qualification.lua']);
assert.equal(options.cwd, repoPaths.abs('ergoptia.linux'));
assert(
	options.env.LUA_PATH.includes('../common/?.lua'),
	'the native fixture loads the real shared driver modules'
);
assert.equal(
	options.stdio,
	'inherit',
	'native failure diagnostics must reach the verification receipt'
);
assert.equal(GATE_COMMANDS['linux-xkb-source'].npm, 'test:linux:xkb-source');
for (const file of [
	repoPaths.expand('{ergoptia.linux}/layouts/adapters/xkb_source_probe.lua'),
	repoPaths.expand('{ergoptia.linux}/hotstrings/engine/magic_key.lua'),
	repoPaths.expand('{ergoptia.linux}/tests/hardware/layouts/run_xkb_source_qualification.lua'),
	repoPaths.expand('{ergoptia.shared}/hotstrings/engine/magic_key_rules.lua')
])
	assert(
		selectGates([file]).has('linux-xkb-source'),
		`${file}: native source proof must be selected`
	);

assert.equal(GATE_COMMANDS['macos-tooltip-canvas'].npm, 'test:macos-tooltip-canvas');
for (const file of [
	'{tools}/diagnostics/macos/windows/macos_tooltip_canvas.py',
	'{tools}/diagnostics/macos/windows/macos_tooltip_canvas.lua',
	'{tools}/diagnostics/macos/windows/macos_tooltip_canvas_observer.py',
	'{tools}/diagnostics/macos/windows/tests/macos_tooltip_canvas_test.py',
	'{tools}/diagnostics/macos/processes/macos_owned_process.py',
	'{tools.test}/run-macos-tooltip-canvas-tests.cjs',
	// The metrics apps page probe pins this page's script census: adding
	// theme_tokens.js to it skipped these controls and failed only on macOS CI.
	'{lab.ui}/metrics_apps/index.html',
	'{ergoptia.macos}/metrics/ui/metrics_apps/init.lua'
].map((each) => repoPaths.expand(each)))
	assert(
		selectGates([file]).has('macos-tooltip-canvas'),
		`${file}: pure canvas controls must be selected`
	);
for (const file of [
	repoPaths.expand('{github.workflows}/ci-macos.yml'),
	repoPaths.expand('{github.workflows}/ci.yml'),
	repoPaths.expand('{github.workflows}/ci-release.yml')
])
	assert(selectGates([file]).has('js'), `${file}: workflow contract tests run in test:js`);

assert.equal(GATE_COMMANDS['linux-http-stream'].npm, 'test:linux:http-stream');
for (const file of [
	repoPaths.expand('{ergoptia.linux}/core/network/adapters/http_client.lua'),
	repoPaths.expand('{ergoptia.linux}/ai/engine/api/api_ollama.lua'),
	repoPaths.expand('{ergoptia.linux}/tests/hardware/run_http_stream_receipts.lua'),
	repoPaths.rel('ai', 'engine/ollama/local_model_policy.lua')
])
	assert(
		selectGates([file]).has('linux-http-stream'),
		`${file}: actual native streaming receipt proof must be selected`
	);

assert.equal(GATE_COMMANDS['linux-runtime-native'].npm, 'test:linux:runtime-native');
for (const file of [
	'{ergoptia.shared}/core/lifecycle/engine/native_worker_owner.lua',
	'{ai}/engine/policy/process_port.lua',
	'{ai}/engine/policy/finite_process_port.lua',
	'{ai}/engine/policy/process_limits.lua',
	'{ai}/engine/ollama/archive_installer.lua',
	'{ergoptia.linux}/core/process/adapters/owned_process.lua',
	'{ergoptia.linux}/ai/engine/ollama/install_files.lua',
	'{ergoptia.linux}/tests/hardware/run_owned_process_native.lua',
	'{ergoptia.linux}/tests/hardware/run_finite_process_port_native.lua',
	'{ergoptia.linux}/tests/hardware/run_service_process_port_native.lua',
	'{ergoptia.linux}/tests/hardware/run_service_running_native.lua',
	'{ergoptia.linux}/tests/hardware/ai/run_ollama_install_files_native.lua',
	'{ergoptia.linux}/tests/hardware/ai/run_ollama_install_files_native.py',
	'{ergoptia.linux}/tests/hardware/core/run_native_subreaper.py',
	'{ergoptia.linux}/tests/hardware/core/run_native_subreaper_teardown.py',
	'{tools.test}/run-linux-runtime-native.cjs',
	'{github.workflows}/ci-linux.yml'
].map((each) => repoPaths.expand(each)))
	assert(
		selectGates([file]).has('linux-runtime-native'),
		`${file}: actual runtime prerequisite proof must be selected`
	);

const failures = [];
for (const file of [
	'TODO.md',
	repoPaths.expand('{tools.test}/test-layouts-registry.cjs'),
	repoPaths.expand('{ergopti.linux.xkb_generation}/tests/test_keystroke_vectors.py')
]) {
	assert(
		selectGates([file]).has('format'),
		`${file}: scoped verification must run CI's actual formatter`
	);
}
assert.equal(GATE_COMMANDS.format.npm, 'format:check');
assert(!GATE_COMMANDS.format.coveredBy, 'the formatter self-tests do not check source formatting');
for (const args of [['--all'], ['--all', '--diagnose']]) {
	try {
		const actual = plan(args);
		assert(
			actual.includes('hs') && actual.includes('hs-e2e'),
			'a full audit must exercise Hammerspoon'
		);
		assert.deepEqual(
			[...actual].sort(),
			Object.keys(GATE_COMMANDS)
				.filter((gate) => !GATE_COMMANDS[gate].coveredBy)
				.sort(),
			'every independent gate must appear exactly once in the full plan'
		);
		for (const [gate, spec] of Object.entries(GATE_COMMANDS)) {
			if (spec.coveredBy)
				assert(
					actual.includes(spec.coveredBy) && !actual.includes(gate),
					`${gate}: the covering suite must execute instead of its duplicate`
				);
		}
		for (const driver of ['hs', 'linux']) {
			assert(
				actual.indexOf('js') < actual.indexOf(driver),
				'generated writers must finish before driver readers'
			);
		}
	} catch (error) {
		failures.push(`${args.join(' ')}: ${error.message}`);
	}
}
assert.deepEqual(
	plan([]),
	[],
	'ordinary verification must not expand an empty change into a full audit'
);
assert.deepEqual(
	[...selectGates([repoPaths.expand('{ergoptia.macos}/tests/unit/test_probe.lua')]).keys()],
	['hs', 'cross-cutting', 'feature-js'],
	'a focused Hammerspoon test change must not select unrelated platform suites'
);
for (const [file, selected] of [
	['manifest/paths.json', true],
	[repoPaths.rel('tools.maintainer', 'move-folder.cjs'), true],
	[repoPaths.rel('tools.test', 'verify-change.cjs'), false]
])
	assert.equal(selectGates([file]).has('rename-drill'), selected, `${file}: the rename drill`);
// Six dev runs in a row were red on a page nobody had built before the push.
for (const [file, selected] of [
	[repoPaths.rel('site', 'src', 'web', 'routes', '(site)', 'docs', '+page.svelte'), true],
	['vite.config.js', true],
	[repoPaths.rel('site', 'tests', 'probe.test.js'), false],
	[repoPaths.rel('tools.test', 'verify-change.cjs'), false],
	['package.json', false]
])
	assert.equal(
		selectPushGates([file]).has('site'),
		selected,
		`${file} ${selected ? 'must' : 'must not'} build and walk the site`
	);
assert.deepEqual(
	[
		...selectGates([
			repoPaths.expand('{docs.audits}/performance/ahk/2026_09_13/probe/report.md')
		]).keys()
	],
	['format', 'report-style', 'cross-cutting', 'feature-js'],
	'a historical performance report must not rebuild every driver or run the complete JS suite'
);
assert.deepEqual(
	[
		...selectGates([
			repoPaths.expand('{docs.audits}/performance/ahk/report.md'),
			repoPaths.expand('{tools.test}/probe.cjs')
		]).keys()
	],
	['format', 'js'],
	'tool changes must retain the full JS gate, which already covers report style'
);
for (const file of [
	repoPaths.expand('{ergoptia.shared}/shortcuts/data/magic_editor.ahk'),
	repoPaths.expand('{ergoptia.hotstrings_catalogue}/scope_overrides.ahk'),
	repoPaths.rel('ai', 'data/local_model_policy.ahk'),
	repoPaths.expand('{ergoptia.shared}/modules/future/owner.ahk')
]) {
	const gates = selectGates([file]);
	for (const gate of ['ahk-encoding', 'ahk-suite', 'ahk-parse', 'ahk-e2e'])
		assert(gates.has(gate), `${file}: portable AHK policy must retain ${gate}`);
	assert(
		!gates.has('hs') && !gates.has('linux'),
		`${file}: AHK policy does not select unrelated Lua suites`
	);
}
const mixedAhk = selectGates([
	repoPaths.expand('{docs.audits}/performance/ahk/report.md'),
	repoPaths.expand('{ergoptia.windows}/metrics/engine/reader/db.ahk')
]);
for (const gate of ['report-style', 'ahk-encoding', 'ahk-suite', 'ahk-parse', 'ahk-e2e']) {
	assert(mixedAhk.has(gate), `mixed report and production AHK must retain ${gate}`);
}
for (const file of [
	repoPaths.rel('ergoptia.docs', 'memory/windows-ahk.md'),
	repoPaths.expand('{agents}/skills/verify-change/SKILL.md'),
	repoPaths.rel('ergoptia.docs', '_generated/architecture.md'),
	repoPaths.expand('{docs.audits}/ahk/report.md'),
	repoPaths.expand('{docs.audits}/performance/probe.json')
]) {
	assert(selectGates([file]).has('js'), `${file}: non-report consumers retain the JS gate`);
}
assert.deepEqual(failures, [], 'explicit full verification cannot omit declared suites');
assert.equal(GATE_COMMANDS['report-style'].npm, 'lint:conventions:strict');
assert.equal(
	loadInventory(path.resolve(__dirname, '../..')).checks.filter(
		(check) =>
			check.cmd === 'npm' &&
			JSON.stringify(check.args) ===
				JSON.stringify(['run', '--silent', 'lint:conventions:strict']) &&
			!check.platforms
	).length,
	1,
	'the JS suite must retain the exact command that subsumes report-style'
);
// A green native suite cannot expose UnsetError accepted by AssertThrows.
// Every AHK edit must retain the portable static guard even without Windows.
for (const file of [
	repoPaths.expand('{ergoptia.windows}/tests/unit/ai/menu/test_regressions.ahk'),
	repoPaths.expand('{ergoptia.windows}/tests/meta/test_probe.ahk'),
	repoPaths.expand('{ergoptia.windows}/modules/llm/probe.ahk'),
	'probe.ahk'
]) {
	assert(
		selectGates([file]).has('ahk-loop-capture'),
		`${file}: AHK-only verification must reject false-green loop captures`
	);
}
assert.equal(GATE_COMMANDS['ahk-loop-capture'].npm, 'test:ahk-loop-capture');
assert.equal(GATE_COMMANDS['ahk-loop-capture'].coveredBy, 'js');
for (const files of [
	[repoPaths.expand('{ergoptia.shared}/modules/future/owner.ahk')],
	[
		repoPaths.expand('{ergoptia.windows}/tests/unit/ai/menu/test_regressions.ahk'),
		repoPaths.expand('{tools.test}/probe.cjs')
	]
]) {
	const gates = selectGates(files);
	assert(gates.has('js'), 'the covering suite must remain selected');
	assert(!gates.has('ahk-loop-capture'), 'JS must execute the loop guard exactly once');
}
assert(
	!selectGates([repoPaths.expand('{ergoptia.windows}/modules/probe.lua')]).has('ahk-loop-capture'),
	'a non-AHK edit must not select the standalone Windows language guard'
);
assert.equal(
	loadInventory(root).checks.filter(
		(check) =>
			check.cmd === 'node' &&
			JSON.stringify(check.args) ===
				JSON.stringify([repoPaths.expand('{tools.test}/test-ahk-loop-capture.cjs')]) &&
			!check.platforms
	).length,
	1,
	'the covering JS suite must execute the exact portable loop guard once'
);
console.log(
	'verify-change full plan: complete inventory, diagnostic mode and narrow defaults passed.'
);
