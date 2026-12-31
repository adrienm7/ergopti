// tools/test/push_gates/verify_rules.test.cjs

/**
 * ==============================================================================
 * MODULE: Rules From A File To Its Gates
 * DESCRIPTION:
 * Holds which gate a changed file runs. The native gates name their files one by one:
 * three of those had moved, so that a change of the Linux magic key or of the gesture
 * actions no longer ran the gate that proves them. Each must exist.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { test } = require('node:test');
const {
	RULES,
	GATE_COMMANDS,
	DRIVER_OF_GATE,
	FEATURE_DRIVER_GATES
} = require('../verify-change.cjs');
const { loadInventory } = require('../lib/js-feature-inventory.cjs');
const Android = require('../../lib/android-app.cjs');
const Ios = require('../../lib/ios-app.cjs');
const LauncherLinuxBuild = require('../run-linux-swift-launcher-build.cjs');
const { REPO_ROOT, expand, rel } = require('../../lib/repo-paths.cjs');
const { gates: FILES } = require('../fixtures/push_gates/rule_files.json');

const ruleOf = (gate) => RULES.find((rule) => rule.gate === gate);
/** Whether a gate runs for a file, given by its manifest place. */
const runs = (gate, file) => Boolean(ruleOf(gate).match(expand(file)));

test('every file a native gate names exists, and its change runs the gate', () => {
	for (const [gate, files] of Object.entries(FILES))
		for (const file of files) {
			assert.ok(fs.existsSync(path.join(REPO_ROOT, expand(file))), `${gate}: ${file} moved`);
			assert.equal(runs(gate, file), true, `${gate}: ${file}`);
			assert.equal(runs(gate, `${file}.bak`), false, `${gate}: ${file}.bak`);
		}
});

// The folders and kinds of files a gate runs for, and what it leaves out.
const CASES = {
	format: {
		yes: ['a.js', 'a.md', 'a.json', 'a.svelte', 'a.py', 'a.java'],
		no: ['a.lua', 'a.ahk', 'a.pyc', 'a.javac', 'py']
	},
	'ahk-encoding': { yes: ['a.ahk'], no: ['a.ahkx', 'a.lua'] },
	'ahk-loop-capture': { yes: ['a.ahk'], no: ['a.ahkx', 'a.lua'] },
	'ahk-suite': {
		yes: [
			'{ergoptia.windows}/a.ahk',
			'{ergoptia.windows}/tests/a.ahk',
			'{ergoptia.shared}/a.ahk',
			'{ergoptia.shared}/core/features.json',
			'{ergoptia.shared}/core/ports/a.js',
			'{ergoptia.shared}/core/text/data/domain/a.js',
			'{ergoptia.shared}/settings/data/config_schema/a.json',
			'{ergoptia.shared}/tests/a.json',
			'{ergoptia.shared}/layouts/data/a.toml'
		],
		no: [
			'{ergoptia.windows}/a.ps1',
			'elsewhere/a.ahk',
			'{ergoptia.shared}/a.lua',
			'{ergoptia.shared}/core/features.toml',
			'{ergoptia.shared}/layouts/a.toml'
		]
	},
	'ahk-parse': {
		yes: ['{ergoptia.windows}/a.ahk', '{ergoptia.shared}/a.ahk'],
		no: [
			'{ergoptia.windows}/tests/a.ahk',
			'{ergoptia.shared}/tests/a.ahk',
			'{ergoptia.windows}/a.ps1',
			'elsewhere/a.ahk'
		]
	},
	'windows-exe-surface': {
		yes: ['{ergoptia.windows}/a.ahk', '{ergoptia.windows}/vendor/a.ps1'],
		no: ['{ergoptia.windows}/tests/a.ahk', '{ergoptia.windows}/a.dll', '{ergoptia.shared}/a.ahk']
	},
	'report-style': {
		yes: ['{docs}/audits/performance/a/b.md'],
		no: ['{docs}/audits/performance/a.json', '{docs}/audits/a.md']
	},
	js: {
		yes: [
			'{github}/workflows/ci.yml',
			'x/adapters/a.lua',
			'x/common/a.lua',
			'{ergoptia.macos}/launcher/a.swift',
			'{layouts.registry}/a.keylayout',
			'{tools}/a.sh',
			'x/locales/a.txt',
			'a.json',
			'a.toml',
			'a.js',
			'a.cjs',
			'a.svelte',
			'a.md'
		],
		no: [
			'{docs}/audits/performance/a.md',
			'{github}/a.yml',
			'{ergoptia.macos}/a.swift',
			'x/a.lua',
			'a.jsonc',
			'a.txt'
		]
	},
	'macos-tooltip-canvas': {
		yes: [
			'{tools}/diagnostics/macos_tooltip_canvas.py',
			'{tools}/diagnostics/macos_webview_binding.py',
			'{tools}/diagnostics/macos_action_picker_pool.py',
			'{tools}/diagnostics/macos_layout_manager_pool.py',
			'{tools}/diagnostics/macos_permission_dialog_pool.py',
			'{tools}/diagnostics/macos_metrics_apps_page.py',
			'{tools}/diagnostics/macos_webview_raw_delete.lua',
			'{tools}/diagnostics/macos_owned_process.py',
			'{tools}/test/run-macos-tooltip-canvas-tests.cjs',
			'{ergoptia.shared}/ui/metrics_apps/index.html',
			'{ergoptia.macos}/metrics/ui/metrics_apps/init.lua'
		],
		no: ['{tools}/diagnostics/a.py', '{ergoptia.shared}/ui/metrics_apps/index.js']
	},
	'xkb-python': {
		yes: [
			'{ergopti.linux}/a',
			'{ergopti.linux.xkb_generation}/a',
			'{ergopti.linux.xkb_installation}/a',
			'{layouts.registry}/a',
			'{ergoptia.shared}/layouts/data/a'
		],
		no: ['{ergoptia.shared}/layouts/a', '{ergoptia.linux}/a']
	},
	'swift-launcher': {
		yes: ['{ergoptia.macos}/launcher/a.swift'],
		no: ['{ergoptia.macos}/a.swift']
	},
	'swift-launcher-linux': {
		yes: ['{ergoptia.macos}/launcher/a.swift', '{tools}/mutation/swift/a.cjs'],
		no: ['{ergoptia.macos}/a.swift', '{tools}/mutation/a.cjs']
	},
	hs: {
		yes: [
			'{tools}/diagnostics/macos_action_picker_pool_observer.lua',
			'{ergoptia.macos}/a.sh',
			'{ergoptia.shared}/tests/a.json',
			'{ergoptia.shared}/a.lua'
		],
		no: ['{ergoptia.macos}/a.md', '{ergoptia.shared}/a.js', '{ergoptia.linux}/a.lua', 'x/a.lua']
	},
	linux: {
		yes: ['{ergoptia.linux}/a.sh', '{ergoptia.shared}/tests/a.json', '{ergoptia.shared}/a.lua'],
		no: ['{ergoptia.linux}/a.md', '{ergoptia.shared}/a.js', '{ergoptia.macos}/a.lua', 'x/a.lua']
	},
	'linux-xkb-source': {
		yes: ['{ergoptia.shared}/layouts/data/a'],
		no: ['{ergoptia.shared}/layouts/a']
	},
	'go-route-plan': {
		yes: ['{ergoptia.shared}/core/network/native/go/route_plan/a.go'],
		no: ['{ergoptia.shared}/core/network/native/go/a.go']
	},
	'rename-drill': {
		yes: ['manifest/a.json', '{tools}/maintainer/a.json', '{tools}/ci/drills/rename-drill-a.cjs'],
		no: ['x/manifest/a.json', '{tools}/ci/drills/a.cjs', '{tools}/lib/a.cjs']
	},
	'windows-proxy-relay-e2e': {
		yes: ['{tools}/test/fixtures/ollama-stub/a.go'],
		no: ['{tools}/test/fixtures/a.go']
	}
};
CASES['ahk-e2e'] = CASES['ahk-parse'];
for (const [gate, driver] of [
	['hs-e2e', '{ergoptia.macos}'],
	['linux-e2e', '{ergoptia.linux}']
])
	CASES[gate] = {
		yes: [`${driver}/a.lua`, '{ergoptia.shared}/a.lua'],
		no: [`${driver}/a.sh`, `${driver}/tests/a.lua`, '{ergoptia.shared}/tests/a.lua', 'x/a.lua']
	};
for (const gate of ['go-proxy-relay', 'windows-proxy-relay-e2e']) {
	const relay = '{ergoptia.shared}/core/network/native/go/native_http';
	CASES[gate] = {
		yes: [
			`${relay}/proxyrelay/a.go`,
			`${relay}/cmd/ergopti-proxy-relay/a.go`,
			...(CASES[gate]?.yes ?? [])
		],
		no: [`${relay}/a.go`, `${relay}/cmd/a.go`, ...(CASES[gate]?.no ?? [])]
	};
}

test('a gate runs for its folders and kinds of files, and for no other', () => {
	for (const [gate, { yes, no }] of Object.entries(CASES)) {
		for (const file of yes) assert.equal(runs(gate, file), true, `${gate}: ${file}`);
		for (const file of no) assert.equal(runs(gate, file), false, `${gate}: ${file}`);
	}
});

test('the phone keyboards answer for what reaches them', () => {
	assert.equal(runs('android', `${Android.APP}a.java`), true);
	assert.equal(runs('ios', `${Ios.APP}a.swift`), true);
	for (const gate of ['android', 'ios']) assert.equal(runs(gate, 'x/a.java'), false);
});

test('every rule is held by a case, says why, and has a command of the package', () => {
	const held = [...Object.keys(FILES), ...Object.keys(CASES), 'android', 'ios'];
	assert.deepEqual(
		RULES.map(({ gate }) => gate).filter((gate) => !held.includes(gate)),
		[]
	);
	const { scripts } = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8'));
	for (const { gate, why } of RULES) {
		assert.ok(why.length > 20, gate);
		const { npm, ahk } = GATE_COMMANDS[gate];
		assert.ok(npm ? scripts[npm] : ahk, `${gate} runs nothing`);
	}
});

test('the script of a covered gate is a check of the suite', () => {
	const { checks } = loadInventory(REPO_ROOT);
	const { scripts } = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, 'package.json'), 'utf8'));
	for (const gate of ['ahk-loop-capture', 'report-style', 'windows-exe-surface']) {
		const { npm, script } = GATE_COMMANDS[gate];
		if (script) assert.ok(scripts[npm].includes(`/${path.posix.basename(script)}`), npm);
		const owners = checks.filter(({ args }) => args.includes(npm) || args.includes(script));
		assert.equal(owners.length, 1, gate);
	}
});

const NPM = {
	format: 'format:check',
	'ahk-encoding': 'test:ahk-encoding',
	'ahk-loop-capture': 'test:ahk-loop-capture',
	'report-style': 'lint:conventions:strict',
	'windows-exe-surface': 'test:windows-exe-av-surface',
	js: 'test:js',
	'macos-tooltip-canvas': 'test:macos-tooltip-canvas',
	'swift-launcher': 'test:macos-swift-launcher',
	'swift-launcher-linux': 'test:linux:swift-launcher-build',
	'xkb-python': 'test:xkb',
	hs: 'test:hs',
	'hs-e2e': 'test:hs:e2e',
	linux: 'test:linux',
	'linux-e2e': 'test:linux:e2e',
	'linux-xkb-source': 'test:linux:xkb-source',
	'linux-http-stream': 'test:linux:http-stream',
	'linux-network-runtime': 'test:linux:network-runtime',
	'go-route-plan': 'test:go-route-plan',
	'go-proxy-relay': 'test:go-proxy-relay',
	'windows-proxy-relay-e2e': 'test:windows-proxy-relay-e2e',
	'windows-proxy-override-e2e': 'test:windows-proxy-override-e2e',
	'perplexity-agent-e2e': 'test:perplexity-agent-e2e',
	'linux-nix-native': 'test:linux:nix-native',
	'linux-updater-temp-native': 'test:linux:updater-temp-native',
	'linux-updater-archive-native': 'test:linux:updater-archive-native',
	'linux-archive-source-controls': 'test:linux:archive-source-controls',
	'linux-managed-http-native': 'test:linux:managed-http-native',
	'linux-window-switch': 'test:linux:window-switch',
	'linux-runtime-native': 'test:linux:runtime-native',
	'linux-portable-network-native': 'test:linux:portable-network-native',
	'linux-fd-sha256-native': 'test:linux:fd-sha256-native',
	android: 'test:android',
	ios: 'test:ios',
	'ahk-parse': 'test:ahk-parse',
	site: 'test:site',
	'rename-drill': 'test:rename-drill:linux',
	'cross-cutting': 'test:js:always',
	'feature-js': 'test:js'
};
const COVERED = [
	'ahk-loop-capture',
	'report-style',
	'windows-exe-surface',
	'cross-cutting',
	'feature-js'
];
const ON_LINUX = [
	'linux-nix-native',
	'linux-updater-temp-native',
	'linux-updater-archive-native',
	'linux-archive-source-controls',
	'linux-managed-http-native',
	'linux-window-switch',
	'rename-drill'
];
const ON_WINDOWS = [
	'windows-proxy-relay-e2e',
	'windows-proxy-override-e2e',
	'perplexity-agent-e2e'
];

test('each gate has its command, the suite that covers it and the only system it runs on', () => {
	const of = (key) =>
		Object.fromEntries(
			Object.entries(GATE_COMMANDS)
				.filter(([, spec]) => spec[key] !== undefined)
				.map(([gate, spec]) => [gate, spec[key]])
		);
	const all = (gates, value) => Object.fromEntries(gates.map((gate) => [gate, value]));
	assert.deepEqual(of('npm'), NPM);
	assert.deepEqual(of('coveredBy'), all(COVERED, 'js'));
	assert.deepEqual(of('script'), {
		'ahk-loop-capture': rel('tools.test', 'test-ahk-loop-capture.cjs'),
		'windows-exe-surface': rel('tools.test', 'test-windows-exe-av-surface.cjs')
	});
	assert.deepEqual(of('platform'), {
		'swift-launcher': 'darwin',
		'swift-launcher-linux': 'linux',
		...all(ON_WINDOWS, 'win32'),
		...all(ON_LINUX, 'linux')
	});
	assert.deepEqual(of('wine'), {
		'ahk-parse': 'load-check',
		'ahk-suite': 'suite',
		'ahk-e2e': 'e2e'
	});
	assert.deepEqual(of('ahk'), { 'ahk-suite': 'run_all.ahk', 'ahk-e2e': 'e2e/run_e2e.ahk' });
	assert.deepEqual(of('checks'), { 'feature-js': true });
	assert.deepEqual(of('unavailable'), {
		android: Android.unavailable,
		ios: Ios.unavailable,
		'swift-launcher-linux': LauncherLinuxBuild.unavailable
	});
	assert.deepEqual(of('deferral'), { android: Android.NETWORK_EXIT });
	assert.deepEqual(Object.keys(of('windowsDeferral')), ['hs-e2e', 'linux-e2e']);
	assert.deepEqual(FEATURE_DRIVER_GATES, ['ahk-suite', 'hs', 'linux']);
	assert.deepEqual(DRIVER_OF_GATE, { 'ahk-suite': 'windows', hs: 'macos', linux: 'linux' });
});
