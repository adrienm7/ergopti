// tools/test/push_gates/verify_selection.test.cjs

/**
 * ==============================================================================
 * MODULE: Gates And Tests A Change Selects
 * DESCRIPTION:
 * Holds, over a small repository, which gates a change runs and which tests each of
 * them keeps. A test left out here is a red the push does not see.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');
const { APP, loadPlanner } = require('./helpers/planner.cjs');

const T = {
	linuxTap: `${APP}/linux/tests/unit/tap_hold/test_rows.lua`,
	linuxCore: `${APP}/linux/tests/unit/keyboard/test_network_client.lua`,
	linuxCoreOther: `${APP}/linux/tests/unit/keyboard/test_clock.lua`,
	linuxMeta: `${APP}/linux/tests/meta/test_sources.lua`,
	linuxFar: `${APP}/linux/tests/unit/other/test_far.lua`,
	linuxNames: `${APP}/linux/tests/unit/other/test_names.lua`,
	linuxHelper: `${APP}/linux/tests/support/tap_hold/tap_rows_helper.lua`,
	macosTap: `${APP}/macos/tests/unit/tap_hold/test_rows.lua`,
	windowsTap: `${APP}/windows/tests/unit/tap_hold/test_rows.ahk`,
	windowsQuotes: `${APP}/windows/tests/unit/other/test_quotes.ahk`,
	windowsMeta: `${APP}/windows/tests/meta/test_sources.ahk`
};
const LIBRARY = rel('tools.lib', 'some_library.cjs');
const LANE = rel('github', 'ci-lane.yml');
const FILES = {
	[T.linuxTap]: '',
	[T.linuxCore]: '',
	[T.linuxCoreOther]: '',
	[T.linuxMeta]: '',
	[T.linuxFar]: "require('tests.support.tap_hold.tap_rows_helper')",
	[T.linuxNames]: "read('platform_rows.sh') read('shared_layers.json') read('ci-lane.yml')",
	[T.linuxHelper]: '',
	[T.macosTap]: '',
	[T.windowsTap]: '',
	[T.windowsQuotes]: 'Body("DeadKey")',
	[T.windowsMeta]: '',
	[`${APP}/windows/platform/keys.ahk`]: 'DeadKey(x) {\n}',
	[`${APP}/linux/platform/platform_rows.sh`]: '',
	[`${APP}/linux/node_modules/platform_rows.sh`]: '',
	[`${APP}/linux/__pycache__/platform_rows.sh`]: '',
	[`${APP}/linux/.git/platform_rows.sh`]: '',
	[LIBRARY]: '',
	[LANE]: '',
	'elsewhere/test-tap-hold.cjs': '',
	't/test-tap-hold.cjs': 'nothing',
	't/test-library.cjs': "require('../lib/some_library.cjs')",
	't/test-always.cjs': "read('some_library.cjs')",
	't/test-scan.cjs': ''
};
const CHECKS = [
	{ id: 'scan', args: ['t/test-scan.cjs'] },
	{ id: 'tap', args: ['t/test-tap-hold.cjs'] },
	{ id: 'library', args: ['--test', 't/test-library.cjs'] },
	{ id: 'always', args: ['t/test-always.cjs'], always: true },
	{ id: 'always tap', args: ['t/test-tap-hold-always.cjs'], always: true }
];

/** A planner over that repository; `scanning` are the checks its record names. */
function planner(scanning = [], options = {}) {
	const asked = [];
	const planner_ = loadPlanner({
		files: FILES,
		checks: CHECKS,
		domains: ['keyboard', 'tap_hold'],
		doubles: {
			'./lib/check-scans.cjs': {
				checksScanning: (checks, files) => {
					asked.push([checks.map(({ id }) => id), files]);
					return scanning;
				}
			},
			'./lib/check-sources.cjs': {
				checkSources: ({ args }) => [{ depth: 0, source: FILES[args.at(-1)] ?? '' }],
				checkSourceText: ({ args }) => FILES[args.at(-1)] ?? ''
			}
		},
		...options
	});
	return { ...planner_, asked };
}
const scope = (planner_, files, text) => {
	const { tests, unscoped } = planner_.driverTestScope(
		files,
		text === undefined ? undefined : () => text
	);
	return {
		tests: Object.fromEntries([...tests].map(([driver, set]) => [driver, [...set].sort()])),
		unscoped: Object.fromEntries(unscoped)
	};
};
const NONE = { windows: [], macos: [], linux: [] };

test('a feature source runs the tests of its feature on every driver', () => {
	const { tests, unscoped } = scope(planner(), [`${APP}/windows/tap_hold/engine/a.ahk`]);
	assert.deepEqual(tests, {
		windows: [T.windowsTap],
		macos: [T.macosTap],
		linux: [T.linuxMeta, T.linuxFar, T.linuxTap].sort()
	});
	assert.deepEqual(unscoped, NONE);
});

test('a shared source of one language runs on the drivers of that language', () => {
	const lua = scope(planner(), [`${APP}/common/tap_hold/engine/a.lua`]).tests;
	assert.deepEqual([lua.windows, lua.macos], [[], [T.macosTap]]);
	assert.ok(lua.linux.includes(T.linuxTap));
	const ahk = scope(planner(), [`${APP}/common/tap_hold/engine/a.ahk`]).tests;
	assert.deepEqual(ahk, { windows: [T.windowsTap], macos: [], linux: [] });
});

test('an area of a feature keeps the tests that name it', () => {
	const { tests } = scope(planner(), [`${APP}/linux/keyboard/network/client.lua`]);
	assert.deepEqual(tests.linux, [T.linuxMeta, T.linuxCore].sort());
	const whole = scope(planner(), [`${APP}/linux/keyboard/engine/client.lua`]).tests;
	assert.deepEqual(whole.linux, [T.linuxMeta, T.linuxCore, T.linuxCoreOther].sort());
});

test('a changed test runs itself, and a deleted one nothing', () => {
	assert.deepEqual(scope(planner(), [T.linuxTap]), {
		tests: { ...NONE, linux: [T.linuxTap] },
		unscoped: NONE
	});
	assert.deepEqual(scope(planner(), [`${APP}/linux/tests/unit/test_gone.lua`]).tests, NONE);
	assert.deepEqual(scope(planner(), [`${APP}/linux/tap_hold/README.md`]).tests, NONE);
});

test('a source no feature owns runs the tests that name it, or is said uncovered', () => {
	const named = scope(planner(), [`${APP}/linux/platform/platform_rows.sh`]);
	assert.deepEqual(named, {
		tests: { ...NONE, linux: [T.linuxMeta, T.linuxNames].sort() },
		unscoped: NONE
	});
	const blind = `${APP}/linux/platform/other_rows.sh`;
	assert.deepEqual(scope(planner(), [blind]).unscoped, { ...NONE, linux: [blind] });
	const everywhere = `${APP}/common/other_rows.json`;
	assert.deepEqual(scope(planner(), [everywhere]).unscoped, {
		windows: [everywhere],
		macos: [everywhere],
		linux: [everywhere]
	});
	assert.deepEqual(scope(planner(), [rel('tools', 'other_rows.sh')]).unscoped, NONE);
});

test('an AutoHotkey source runs the tests that quote its functions, deleted ones too', () => {
	const keys = `${APP}/windows/platform/keys.ahk`;
	assert.deepEqual(scope(planner(), [keys]).tests.windows, [T.windowsQuotes]);
	const gone = `${APP}/windows/platform/gone.ahk`;
	assert.deepEqual(scope(planner(), [gone]).tests.windows, []);
	assert.deepEqual(scope(planner(), [gone], '-DeadKey(x) {').tests.windows, [T.windowsQuotes]);
});

test('shared data also runs the tests of other features that read it', () => {
	const { tests } = scope(planner(), [`${APP}/common/tap_hold/data/shared_layers.json`]);
	assert.ok(tests.linux.includes(T.linuxNames));
	assert.ok(tests.linux.includes(T.linuxTap));
	const engine = scope(planner(), [`${APP}/common/tap_hold/engine/shared_layers.json`]).tests;
	assert.equal(engine.linux.includes(T.linuxNames), false);
});

test('a row of the menu runs the feature it names, and the menu when it names none', () => {
	const menu = `${APP}/common/menu/data/menu.toml`;
	const tap = scope(planner(), [menu], '+tap_hold = 1');
	assert.deepEqual(tap.tests.macos, [T.macosTap]);
	assert.deepEqual(tap.unscoped, NONE);
	assert.deepEqual(scope(planner(), [menu], '+other = 1').unscoped.linux, [menu]);
	assert.deepEqual(scope(planner(), [menu]).unscoped.linux, [menu]);
	assert.deepEqual(scope(planner(), [menu], '').unscoped.linux, [menu]);
	const { changedFeatures } = planner();
	assert.deepEqual(
		changedFeatures([menu], () => '+keyboard\n+tap_hold'),
		['keyboard', 'tap_hold']
	);
	assert.deepEqual(
		changedFeatures([menu], () => null),
		[]
	);
	assert.deepEqual(changedFeatures([menu]), []);
});

test('the features of a change are those of its driver sources and shared data', () => {
	const { changedFeatures } = planner();
	const of = (...files) => changedFeatures(files, () => '');
	assert.deepEqual(of(`${APP}/linux/tap_hold/a.lua`, `${APP}/macos/keyboard/a.lua`), [
		'keyboard',
		'tap_hold'
	]);
	assert.deepEqual(of(`${APP}/common/tap_hold/a.json`), ['tap_hold']);
	for (const file of ['a.lua', 'a.ahk'])
		assert.deepEqual(of(`${APP}/common/tap_hold/${file}`), [], file);
	assert.deepEqual(
		changedFeatures([`${APP}/linux/platform/a.lua`], () => '+tap_hold'),
		[],
		'only the menu data is read by its lines'
	);
});

test('a check that names a changed file runs, and one whose script changed', () => {
	const { jsChecksForFiles } = planner();
	const of = (...files) => jsChecksForFiles({ checks: CHECKS }, files);
	assert.deepEqual(of(LIBRARY), ['library']);
	assert.deepEqual(of('t/test-library.cjs', 't/test-scan.cjs'), ['scan', 'library']);
	assert.deepEqual(of('t/other.cjs'), []);
	assert.deepEqual(of(T.linuxTap), [], 'the js rule does not match a driver test');
	const inventory = { checks: CHECKS };
	assert.deepEqual(jsChecksForFiles(inventory, [LIBRARY]), ['library']);
	assert.deepEqual(jsChecksForFiles(inventory, ['t/test-scan.cjs']), ['scan']);
});

const selected = (planner_, files, options) =>
	Object.fromEntries(planner_.selectGates(files, options));

test('a change without a rule still runs what every change runs', () => {
	const { asked, ...own } = planner();
	assert.deepEqual(selected(own, ['a.txt']), {
		'cross-cutting': {
			why: 'ratchets, alias parity, i18n keys, structure plan, generated drift and other repository-wide checks run for every change, because a change anywhere can move them',
			sample: ['2 "always" checks of the JS feature inventory']
		}
	});
	assert.deepEqual(asked, [[['scan', 'tap', 'library'], ['a.txt']]]);
	assert.deepEqual(selected(own, []), {});
});

test('a rule keeps its reason and its first three files', () => {
	const files = ['1.json', '2.json', '3.json', '4.json'];
	const { format, js, ...rest } = selected(planner(), files);
	assert.deepEqual(rest, {}, 'the js gate stands for the checks of every change');
	assert.deepEqual([format.sample, format.changedOnly], [files.slice(0, 3), true]);
	assert.match(format.why, /^CI checks actual/);
	assert.deepEqual(
		[js.checks, js.sample],
		[
			['always', 'always tap'],
			['always', 'always tap']
		]
	);
});

test('the js gate runs the checks of the change in the order of the inventory', () => {
	const files = [LIBRARY, `${APP}/linux/tap_hold/a.json`];
	const { js, ...rest } = selected(planner(['scan']), files);
	assert.deepEqual(
		js.checks,
		CHECKS.map(({ id }) => id)
	);
	assert.deepEqual(js.sample, ['scan', 'tap', 'library']);
	assert.equal(rest['feature-js'], undefined);
	assert.equal(rest['cross-cutting'], undefined);
});

test('a gate the js gate stands for keeps its check in it', () => {
	const report = `${rel('docs')}/audits/performance/a.md`;
	const own = planner([], {
		checks: [
			{ id: 'loops', args: [rel('tools.test', 'test-ahk-loop-capture.cjs')] },
			{ id: 'conventions', args: ['run', 'lint:conventions:strict'] },
			{ id: 'whole', args: ['run', 'format:check'] }
		]
	});
	assert.ok(selected(own, [report])['report-style'], 'alone, it runs by itself');
	const beside = (...files) => selected(own, [...files, 'a.json']);
	assert.equal(beside(report)['report-style'], undefined);
	assert.deepEqual(beside(report).js.checks, ['conventions']);
	assert.deepEqual(beside('a.ahk').js.checks, ['loops']);
	assert.deepEqual(beside().js.checks, []);
});

test('the checks that scan a folder run although no rule names the file', () => {
	const gates = selected(planner(['scan', 'a', 'b', 'c']), ['a.txt']);
	assert.deepEqual(gates['feature-js'], {
		why: 'the JS checks that scan the folder of a changed file',
		sample: ['scan', 'a', 'b'],
		checks: ['scan', 'a', 'b', 'c']
	});
});

test('a feature runs its suites on every driver and its checks', () => {
	const file = `${APP}/linux/tap_hold/engine/a.lua`;
	const gates = selected(planner(['scan']), [file]);
	const why = 'feature tap_hold changed; its tests run on every OS';
	assert.deepEqual(gates['ahk-suite'], {
		why,
		sample: ['tap_hold'],
		files: [T.windowsTap],
		unscoped: []
	});
	assert.equal(gates.hs.why, why);
	assert.match(gates.linux.why, /^the Linux driver/, 'its own rule speaks first');
	assert.deepEqual(gates.linux.files, [T.linuxMeta, T.linuxFar, T.linuxTap].sort());
	assert.deepEqual(gates['feature-js'], {
		why: 'the JS checks of feature tap_hold and those that scan the folder of a changed file',
		sample: ['scan', 'tap'],
		checks: ['scan', 'tap']
	});
	const plain = selected(planner(), [`${APP}/linux/keyboard/a.lua`]);
	assert.equal(plain['feature-js'], undefined, 'a feature without a check');
	assert.ok(plain.hs);
});

test('a rule whose gate has no command still selects it, for the run to refuse', () => {
	const own = planner();
	own.RULES.push({ gate: 'nobody wired', why: 'new', match: () => true });
	assert.ok(selected(own, ['a.json'])['nobody wired']);
});

test('a full plan keeps whole suites', () => {
	const file = `${APP}/linux/tap_hold/a.json`;
	const gates = selected(planner(), [file], { full: true });
	assert.equal(gates.linux.files, undefined);
	assert.equal(gates.js.checks, undefined);
	assert.equal(gates.format.changedOnly, undefined);
	assert.equal(gates['cross-cutting'], undefined, 'the js gate covers it');
});

test('a file of the tooling runs the suite of the driver whose test reads it', () => {
	const gates = selected(planner(), [LANE]);
	assert.deepEqual(gates.linux, {
		why: 'a test of this driver reads the changed file',
		sample: [T.linuxNames],
		files: [T.linuxMeta, T.linuxNames],
		unscoped: []
	});
	assert.equal(gates.hs, undefined);
	assert.equal(gates['ahk-suite'], undefined);
	const both = selected(planner(), [LANE, `${APP}/linux/platform/a.sh`]);
	assert.match(both.linux.why, /^the Linux driver/);
});

test('a test kept beside its module runs in the suite of its driver', () => {
	const kept = `${rel('packages')}/features/tap-hold/tests/linux/unit/test_kept.lua`;
	const own = planner([], { files: { ...FILES, [kept]: '' } });
	const gates = selected(own, [kept]);
	assert.deepEqual(gates.linux.files, [kept]);
	assert.equal(gates.hs, undefined);
});

test('the checks of a change are those of every gate it selects', () => {
	const own = planner(['scan']);
	const ids = (...files) => [...own.changeCheckIds(files, () => '')].sort();
	assert.deepEqual(ids('a.txt'), ['always', 'always tap', 'scan']);
	assert.deepEqual(ids(`${APP}/linux/tap_hold/a.lua`), ['always', 'always tap', 'scan', 'tap']);
	const menu = [`${APP}/common/menu/data/menu.toml`];
	assert.ok(own.changeCheckIds(menu, () => '+tap_hold').has('tap'));
});

test('the text of a change is its added and removed lines', () => {
	const asked = [];
	const own = planner([], {
		doubles: {
			'node:child_process': {
				execFileSync: (...args) => {
					asked.push(args);
					return 'diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-old\n+new\n context\n---flag\n';
				}
			}
		}
	});
	assert.equal(own.diffTextReader('a..b')('x'), '-old\n+new\n---flag');
	own.diffTextReader(null)('x');
	const [[command, args, options], [, uncommitted]] = asked;
	assert.equal(command, 'git');
	assert.deepEqual(args, ['diff', '-U0', '--no-color', '--end-of-options', 'a..b', '--', 'x']);
	assert.deepEqual(uncommitted, ['diff', '-U0', '--no-color', 'HEAD', '--', 'x']);
	const { cwd, maxBuffer, ...rest } = options;
	assert.equal(cwd, REPO_ROOT);
	assert.ok(maxBuffer >= 1 << 26);
	assert.deepEqual(rest, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
});

test('the changed files are those of a range or of the working tree', () => {
	const asked = [];
	const answers = [['b', 'a', 'a'], [], ['R  new', 'old', ' M x', '?? y']];
	const own = planner([], {
		doubles: {
			'../lib/host/git-paths.cjs': {
				gitPaths: (root, args) => {
					asked.push([root, args]);
					return answers.shift();
				}
			}
		}
	});
	assert.deepEqual(own.changedFiles('a..b', 'here'), ['b', 'a']);
	assert.deepEqual(own.changedFiles('a..b', 'here'), []);
	assert.deepEqual(own.changedFiles(null, 'here'), ['new', 'old', 'x', 'y']);
	const range = ['diff', '--name-only', '--no-renames', '-z', '--end-of-options', 'a..b', '--'];
	const tree = ['status', '--porcelain=v1', '-z', '--untracked-files=all'];
	assert.deepEqual(asked, [
		['here', range],
		['here', range],
		['here', tree]
	]);
});

test('a damaged answer of Git is an error, never fewer files', () => {
	const { parseChangedPaths } = planner();
	const errors = {
		'Git changed-path stream is missing its terminal NUL': [['a', false]],
		'Git changed-path stream contains an empty path': [
			['a\0\0', false],
			['\0', false]
		],
		'Git status record is missing its status or path': [
			['M a\0', true],
			[' M \0', true],
			['XY a\0', true],
			['xx M a\0', true]
		],
		'Git rename/copy record is missing its original path': [
			['R  new\0', true],
			[' C new\0', true]
		]
	};
	for (const [message, all] of Object.entries(errors))
		for (const args of all) assert.throws(() => parseChangedPaths(...args), { message });
	assert.deepEqual(parseChangedPaths('', true), []);
	assert.deepEqual(parseChangedPaths('RM a b\0"c"\0 D  d \0', true), ['a b', '"c"', ' d ']);
});
