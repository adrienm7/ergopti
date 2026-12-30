// tools/test/push_gates/verify_gates.test.cjs

/**
 * ==============================================================================
 * MODULE: One Gate Of A Change
 * DESCRIPTION:
 * Holds how each kind of gate is started, when this host may leave one to the CI, and
 * that a gate left out says so instead of passing.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { APP, loadPlanner } = require('./helpers/planner.cjs');
const { runPlanner } = require('./helpers/gate_run.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

/** Says the platform is another one for one test. */
function onPlatform(t, name) {
	const own = Object.getOwnPropertyDescriptor(process, 'platform');
	Object.defineProperty(process, 'platform', { ...own, value: name });
	t.after(() => Object.defineProperty(process, 'platform', own));
}

/** Runs one gate alone, in a full audit whose other gates are left out. */
function only(t, gate, change = {}) {
	return runPlanner(t, ['--all', `--only-gates=${gate}`], {
		changed: [],
		...change,
		doubles: {
			'./lib/host-prerequisites.cjs': { GATE_REQUIRES: {}, missingPrerequisites: () => [] },
			'./lib/wine-gate.cjs': { run: assert.fail },
			...change.doubles
		}
	});
}
const DEFERRED =
	'verify-change: required gates passed or were explicitly deferred; deferred native validation remains unexecuted.';

test('a gate of another system is left to its own CI, by name', (t) => {
	onPlatform(t, 'linux');
	for (const [gate, system] of [
		['swift-launcher', 'darwin'],
		['windows-proxy-relay-e2e', 'win32']
	]) {
		const { outcome, started, said } = only(t, gate);
		assert.deepEqual([outcome, started], [0, []]);
		assert.ok(
			said.includes(
				`  skipped: ${gate} requires ${system}; mandatory native CI remains unexecuted here`
			)
		);
		assert.ok(said.includes(`   - ${gate}: 0.0 s (environment-deferral)`));
		assert.equal(said.at(-1), DEFERRED);
	}
	assert.equal(only(t, 'linux-window-switch').started.length, 1);
	assert.equal(only(t, 'hs-e2e').started.length, 1);
});

test('the Lua end-to-end runs need their own system', (t) => {
	onPlatform(t, 'win32');
	for (const gate of ['hs-e2e', 'linux-e2e']) {
		const { started, said } = only(t, gate);
		assert.deepEqual(started, []);
		assert.ok(
			said.some((line) => /^ {2}skipped: the Lua end-to-end runner needs its own OS/.test(line))
		);
	}
});

test('a gate whose prerequisite is absent says which and why', (t) => {
	const asked = [];
	const doubles = {
		'./lib/host-prerequisites.cjs': {
			GATE_REQUIRES: { 'linux-runtime-native': ['zstd', 'go'] },
			missingPrerequisites: (names) => {
				asked.push(names);
				return names.map((name) => ({ name, why: `no ${name}` }));
			}
		}
	};
	const { outcome, started, said } = only(t, 'linux-runtime-native', { doubles });
	assert.deepEqual([outcome, started], [0, []]);
	assert.ok(
		said.includes(
			'  skipped: linux-runtime-native runs in CI only, this host lacks zstd (no zstd), go (no go)'
		)
	);
	assert.equal(only(t, 'go-route-plan', { doubles }).started.length, 1);
	assert.deepEqual(asked, [['zstd', 'go'], []]);
});

test('the Android gate tells a refused download from a red', (t) => {
	const app = (why) => ({ '../lib/android-app.cjs': { NETWORK_EXIT: 75, unavailable: () => why } });
	const absent = only(t, 'android', { doubles: app('no SDK') });
	assert.deepEqual(absent.started, []);
	assert.ok(absent.said.includes('  skipped: no SDK'));
	const refused = only(t, 'android', { doubles: app(''), npm: () => ({ status: 75 }) });
	assert.equal(refused.outcome, 0);
	assert.ok(
		refused.said.includes(
			'  skipped: android: the network refused a download, so nothing was tested here'
		)
	);
	const red = only(t, 'android', { doubles: app(''), npm: () => ({ status: 1 }) });
	assert.equal(red.outcome, 1);
	const other = only(t, 'hs-e2e', { npm: () => ({ status: 75 }) });
	assert.equal(other.outcome, 1, 'the status means that for this gate alone');
});

test('a gate is started with the commit it qualifies and the streams it is heard by', (t) => {
	const doubles = {
		'./lib/source-bound-gates.cjs': {
			sourceBoundEnvironment: (gate, root) => ({ QUALIFIES: `${gate} in ${root === REPO_ROOT}` })
		},
		'./lib/gate-failures.cjs': {
			hear: (gate, run) => ({ ...run(['heard', gate]), said: 'x' })
		}
	};
	const { started } = only(t, 'go-route-plan', { doubles });
	assert.deepEqual(started[0].given, ['run', 'test:go-route-plan']);
	assert.equal(started[0].options.env.QUALIFIES, 'go-route-plan in true');
	assert.deepEqual(started[0].options.stdio, ['heard', 'go-route-plan']);
	const format = runPlanner(t, ['--only-gates=format'], {
		changed: ['a.py'],
		doubles: { './lib/gate-failures.cjs': doubles['./lib/gate-failures.cjs'] }
	});
	assert.deepEqual(format.started[0].options.stdio, ['heard', 'format']);
	assert.equal(format.started[0].options.env.QUALIFIES, undefined);
});

test('the suites of the JS gates are the whole ones in a full audit', (t) => {
	assert.deepEqual(only(t, 'js').started[0].given, ['run', 'test:js']);
	const change = runPlanner(t, ['--only-gates=cross-cutting'], { changed: ['a.txt'] });
	assert.deepEqual(change.started[0].given, ['run', 'test:js:always']);
	const feature = runPlanner(t, ['--only-gates=feature-js'], {
		changed: ['a.txt'],
		doubles: { './lib/check-scans.cjs': { checksScanning: () => ['x', 'y'] } }
	});
	assert.deepEqual(feature.started[0].given, [
		'run',
		'test:js',
		'--',
		'--checks=x,y',
		'--jobs=auto'
	]);
});

test('a change no JS check reads says so', (t) => {
	const { started, said } = runPlanner(t, ['--only-gates=js'], { changed: ['a.js'], checks: [] });
	assert.deepEqual(started, []);
	assert.ok(
		said.includes(
			'  skipped: no JS check reads the changed files; the always-run checks ran, the complete JS suite runs in CI'
		)
	);
});

test('a driver without a test of the change is left to the CI, with what nothing covers', (t) => {
	const file = `${APP}/linux/platform/a.sh`;
	const { said, started } = runPlanner(t, ['--only-gates=linux'], { changed: [file] });
	assert.deepEqual(started, []);
	assert.ok(
		said.includes(`  skipped: no linux test covers ${file}; the complete suite runs in CI`)
	);
	assert.ok(said.includes('  0 test file(s) of this change'));
	const feature = runPlanner(t, ['--only-gates=hs'], {
		changed: [`${APP}/linux/tap_hold/a.sh`],
		domains: ['tap_hold']
	});
	assert.ok(
		feature.said.includes(
			'  skipped: no macos test covers this change; the complete suite runs in CI'
		)
	);
});

test('elsewhere than on Windows the AutoHotkey gates run under Wine', (t) => {
	onPlatform(t, 'linux');
	const asked = [];
	const doubles = {
		'./lib/wine-gate.cjs': {
			run: (...args) => {
				asked.push(args);
				return { status: 0 };
			}
		}
	};
	assert.equal(only(t, 'ahk-parse', { doubles }).outcome, 0);
	only(t, 'ahk-e2e', { doubles });
	const test_ = `${APP}/windows/tests/unit/test_a.ahk`;
	const nearest = [];
	const listed = runPlanner(t, ['--only-gates=ahk-suite', '--range=a..b'], {
		changed: [test_],
		files: { [test_]: '' },
		doubles: {
			...doubles,
			'./lib/nearest-ahk-tests.cjs': {
				nearestAhkTests: (files, range) => {
					nearest.push([files, range]);
					return ['nearest'];
				}
			}
		}
	});
	assert.equal(listed.outcome, 0);
	assert.deepEqual(nearest, [[[test_], 'a..b']]);
	assert.deepEqual(asked, [
		['ahk-parse', 'load-check', undefined, REPO_ROOT],
		['ahk-e2e', 'e2e', undefined, REPO_ROOT],
		['ahk-suite', 'suite', ['nearest'], REPO_ROOT]
	]);
});

const AHK = [
	'C:\\Program Files\\AutoHotkey\\v2\\AutoHotkey64.exe',
	'C:\\Program Files\\AutoHotkey\\AutoHotkey64.exe',
	'C:\\Program Files (x86)\\AutoHotkey\\v2\\AutoHotkey64.exe'
];

/** A Windows host with these interpreters, whose suite leaves this report. */
function windows(t, installed, { report = 'said', status = 0, manifest, ...change } = {}) {
	onPlatform(t, 'win32');
	const runs = [];
	const program = (args, options) => {
		const list = args.find((arg) => arg.startsWith('--files='))?.slice('--files='.length);
		runs.push({ args, options, list: list && fs.readFileSync(list, 'utf8'), files: list });
		if (report !== null) fs.writeFileSync(options.env.ERGOPTI_AHK_RESULTS_FILE, report);
		return { status, signal: null };
	};
	const read = [];
	const validate = (kind) => (text) => {
		read.push([kind, text]);
		return manifest ?? { complete: true, executed_count: 3, planned: 3, errors: [] };
	};
	return {
		runs,
		read,
		change: {
			installed,
			programs: Object.fromEntries(AHK.map((name) => [name, program])),
			...change,
			doubles: {
				'./validate-ahk-suite-manifest.cjs': { validateAhkSuiteManifest: validate('suite') },
				'./validate-ahk-e2e-manifest.cjs': { validateAhkE2eManifest: validate('e2e') },
				...change.doubles
			}
		}
	};
}

test('on Windows the suite runs with the first interpreter, and its report is read', (t) => {
	for (const [at, name] of AHK.entries()) {
		const host = windows(t, AHK.slice(at));
		const { outcome, said } = only(t, 'ahk-suite', {
			...host.change,
			programs: { [name]: host.change.programs[name] }
		});
		assert.equal(outcome, 0);
		assert.ok(said.includes('verify-change: AHK execution manifest complete (3/3).'));
		const [{ args, options }] = host.runs;
		assert.deepEqual(args, ['/ErrorStdOut', 'run_all.ahk']);
		assert.equal(options.cwd, path.join(REPO_ROOT, APP, 'windows', 'tests'));
		assert.deepEqual([options.stdio, options.windowsHide], ['inherit', true]);
		assert.equal(options.env.PATH ?? options.env.Path, process.env.PATH ?? process.env.Path);
		const results = options.env.ERGOPTI_AHK_RESULTS_FILE;
		assert.match(path.basename(results), /^ergopti_ahk_manifest_\d+_\d+\.tap$/);
		assert.equal(path.dirname(results), os.tmpdir());
		assert.equal(fs.existsSync(results), false);
		assert.deepEqual(host.read, [['suite', 'said']]);
	}
	const absent = windows(t, []);
	const { said } = only(t, 'ahk-suite', absent.change);
	assert.ok(said.includes('  skipped: AutoHotkey v2 not installed on this machine'));
	const e2e = windows(t, AHK);
	only(t, 'ahk-e2e', e2e.change);
	assert.deepEqual(e2e.read, [['e2e', 'said']]);
	assert.deepEqual(e2e.runs[0].args, ['/ErrorStdOut', 'e2e/run_e2e.ahk']);
});

test('on Windows the tests of a change are listed for the runner', (t) => {
	const files = {
		[`${APP}/windows/tests/unit/x/test_a.ahk`]: '',
		'packages/features/tap-hold/tests/windows/unit/test_b.ahk': ''
	};
	const host = windows(t, AHK, { changed: Object.keys(files), files });
	const { outcome } = runPlanner(t, ['--only-gates=ahk-suite'], host.change);
	assert.equal(outcome, 0);
	const [{ list, args, files: at }] = host.runs;
	assert.equal(list.split('\n').sort().join('\n'), '\nunit/tap_hold/test_b.ahk\nunit/x/test_a.ahk');
	assert.ok(list.endsWith('\n'));
	assert.match(path.basename(at), /^verify_change_ahk-suite_\d+_\d+\.txt$/);
	assert.equal(args.at(-1), `--files=${at}`);
	assert.equal(fs.existsSync(at), false);
	const outside = windows(t, AHK, {
		changed: Object.keys(files),
		files,
		doubles: { './lib/nearest-ahk-tests.cjs': { nearestAhkTests: () => ['elsewhere/a.ahk'] } }
	});
	assert.throws(() => runPlanner(t, ['--only-gates=ahk-suite'], outside.change), {
		message: `elsewhere/a.ahk is not below ${APP}/windows/tests/`
	});
});

test('a suite that did not say it ran whole is red whatever its status', (t) => {
	const errors = Array.from({ length: 25 }, (_, at) => `error ${at}`);
	const partial = windows(t, AHK, {
		manifest: { complete: false, executed_count: 2, planned: 3, errors }
	});
	const { outcome, errors: said } = only(t, 'ahk-suite', partial.change);
	assert.equal(outcome, 1);
	assert.equal(said[0], 'verify-change: AHK execution manifest incomplete (2/3).');
	assert.deepEqual(
		said.slice(1, 21),
		errors.slice(0, 20).map((error) => `  - ${error}`)
	);
	assert.match(said[21], /^ {2}ahk-suite BASELINE-OR-HISTORY/);
	const silent = windows(t, AHK, { report: null, status: 3 });
	const none = only(t, 'ahk-suite', silent.change);
	assert.equal(none.outcome, 1);
	assert.equal(none.errors[0], 'verify-change: AHK execution manifest incomplete (0/0).');
	assert.match(none.errors[1], /^ {2}- ENOENT/);
	const red = windows(t, AHK, { status: 1 });
	assert.equal(only(t, 'ahk-suite', red.change).outcome, 1, 'a whole run with a red test');
});

test('a gate nobody wired, or started without what it needs, is an error', (t) => {
	onPlatform(t, 'linux');
	const { runGate } = loadPlanner();
	const said = (...args) => runGate(...args).error.message;
	assert.equal(said('nope'), 'gate "nope" has no command in GATE_COMMANDS');
	assert.equal(said('linux', { files: ['a.lua'] }), 'linux runs in the background');
	for (const info of [{}, { checks: [] }])
		assert.equal(said('feature-js', info), 'gate "feature-js" was selected without its checks');
});
