// tools/test/push_gates/change_features.test.cjs

/**
 * ==============================================================================
 * MODULE: Change Feature Map Units
 * DESCRIPTION:
 * Holds which feature a changed file belongs to and which tests cover it. A file
 * mapped to nothing here is a file whose tests a push leaves out.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const Features = require('../lib/change-features.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const APP = Features.APP_ROOT;
const DOMAINS = ['keyboard', 'layouts', 'tap_hold'];

/** An application tree with these folders below its root. */
function application(t, ...folders) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-features-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const folder of folders) fs.mkdirSync(path.join(root, APP, folder), { recursive: true });
	return root;
}

test('the application is the folder of its shared tree', () => {
	assert.equal(APP, path.posix.dirname(rel('ergoptia.shared')));
	assert.deepEqual(Features.FEATURE_ROOTS, ['common', 'windows', 'macos', 'linux']);
});

test('words are read in lower case, whatever separates them', () => {
	assert.deepEqual(Features.tokens('/Tap-Hold_v2.test.LUA'), ['tap', 'hold', 'v2', 'test', 'lua']);
	const names = (text, domain) => Features.namesDomain(Features.tokens(text), domain);
	for (const text of ['tap_hold', 'test tap-hold rows', 'my/Tap/Hold'])
		assert.equal(names(text, 'tap_hold'), true, text);
	for (const text of ['tap', 'hold_tap', 'tap_and_hold', 'taphold', ''])
		assert.equal(names(text, 'tap_hold'), false, text);
});

test('a feature is a folder of at least two trees, sorted', (t) => {
	const root = application(
		t,
		'common/tap_hold',
		'windows/tap_hold',
		'macos/keyboard',
		'linux/keyboard',
		'linux/alone',
		'common/tests',
		'linux/tests',
		'macos/vendor',
		'windows/vendor',
		'common/_generated',
		'linux/_generated'
	);
	for (const tree of ['windows', 'macos']) fs.writeFileSync(path.join(root, APP, tree, 'file'), '');
	assert.deepEqual(Features.featureDomains(root), ['keyboard', 'tap_hold']);
	fs.rmSync(path.join(root, APP, 'windows'), { recursive: true });
	assert.throws(() => Features.featureDomains(root), {
		message: `feature root ${path.join(root, APP, 'windows')} is missing`
	});
});

test('a source belongs to the feature folder that holds it, in any tree', () => {
	const of = (file) => Features.domainsOfFile(`${APP}/${file}`, DOMAINS);
	for (const tree of Features.FEATURE_ROOTS)
		assert.deepEqual(of(`${tree}/tap_hold/engine/a.lua`), ['tap_hold'], tree);
	assert.deepEqual(of('linux/tap_hold/a.lua'), ['tap_hold']);
	assert.deepEqual(of('linux/tap_hold/README.md'), []);
	assert.deepEqual(of('linux/tap_hold'), [], 'a file of that name is no folder');
	assert.deepEqual(of('linux/tests/tap_hold/a.lua'), []);
	assert.deepEqual(of('ios/tap_hold/a.swift'), []);
	assert.deepEqual(Features.domainsOfFile(`${rel('packages')}/x/tap_hold/a.js`, DOMAINS), []);
});

test('a shared corpus belongs to the feature its folder names', () => {
	const of = (file) => Features.domainsOfFile(`${APP}/${file}`, DOMAINS);
	assert.deepEqual(of('common/tests/corpus/tap-hold_rows/a.json'), ['tap_hold']);
	assert.deepEqual(of('common/tests/corpus/keyboard_layouts/a.json'), ['keyboard', 'layouts']);
	assert.deepEqual(of('common/tests/corpus/tap_hold'), []);
	assert.deepEqual(of('common/tests/other/tap_hold/a.json'), []);
	assert.deepEqual(of('common/other/corpus/tap_hold/a.json'), []);
	assert.deepEqual(of('linux/tests/corpus/tap_hold/a.json'), []);
});

test('the rows of the menu name the features their lines spell', () => {
	assert.equal(Features.isMultiFeatureData(`${APP}/common/menu/data/menu.toml`), true);
	assert.equal(Features.isMultiFeatureData(`${APP}/common/menu/engine/a.lua`), false);
	const text = '+id = "tap_hold.delay"\n-keyboard\n+tap\n+hold\n+[keyboard]';
	assert.deepEqual(Features.domainsInText(text, ['tap_hold', 'layouts', 'keyboard']), [
		'keyboard',
		'tap_hold'
	]);
	assert.deepEqual(Features.domainsInText('+tap\n+hold', DOMAINS), [], 'over two lines');
});

test('a check joins the features its script name spells', () => {
	const checks = [
		{ id: 'a', args: ['--test', 't/tap_hold/test-other.cjs'] },
		{ id: 'b', args: ['--test', 't/test-tap-hold.cjs'] },
		{ id: 'c', args: [], always: true },
		{ id: 'd', args: ['x'], always: 'yes' }
	];
	assert.deepEqual(Features.featureJsChecks({ checks }, 'tap_hold'), [checks[1]]);
	assert.deepEqual(Features.alwaysCheckIds({ checks }), ['c']);
});

const KEPT = `${rel('packages')}/features/tap-hold/tests/linux/unit/test_kept.lua`;
const TESTS = [
	`${APP}/linux/tests/unit/tap_hold/test_rows.lua`,
	`${APP}/linux/tests/unit/keyboard/test_tap_hold.lua`,
	`${APP}/linux/tests/support/tap_hold/rows.lua`,
	`${APP}/linux/tests/support/tap_hold/rows.py`,
	`${APP}/linux/tests/support/tap_hold/rows.json`,
	`${APP}/linux/tests/unit/keyboard/test_other.lua`,
	`${APP}/linux/tap_hold/test_source.lua`,
	`${APP}/windows/tests/unit/tap_hold/test_rows.ahk`,
	`${APP}/macos/tests/meta/test_tap_hold.lua`,
	`${APP}/common/tests/lua/tap_hold.lua`,
	KEPT
];

test('the tests of a feature are those whose path below the tests names it', () => {
	const byTree = Features.featureDriverTests(TESTS, 'tap_hold');
	assert.deepEqual(Object.fromEntries(byTree), {
		common: [TESTS[9]],
		windows: [TESTS[7]],
		macos: [TESTS[8]],
		linux: [TESTS[0], TESTS[1], TESTS[2], TESTS[3], KEPT]
	});
});

test('a runner selects its own test files, and the others are helpers', () => {
	const at = (file, driver) => Features.isRunnableTest(file, driver);
	assert.equal(at(TESTS[0], 'linux'), true);
	assert.equal(at(KEPT, 'linux'), true, 'a test kept beside its module');
	assert.equal(at(KEPT, 'macos'), false);
	assert.equal(at(TESTS[0], 'macos'), false);
	assert.equal(at(`${APP}/windows/tests/startup/test_a.ahk`, 'windows'), true);
	assert.equal(at(`${APP}/macos/tests/meta/deep/er/test_a.lua`, 'macos'), true);
	assert.equal(at(`${APP}/linux/tests/unit/a.lua`, 'linux'), false);
	assert.equal(at('linux/tests/unit/test_a.lua', 'linux'), false, 'outside the application');
	assert.deepEqual(Features.driverTestHelpers(TESTS, 'linux'), [TESTS[2], TESTS[3]]);
	assert.deepEqual(Features.driverTestHelpers(TESTS, 'macos'), []);
});

test('shared data is a data folder of the shared tree', () => {
	assert.equal(Features.isSharedData(`${APP}/common/layouts/data/a.json`), true);
	assert.equal(Features.isSharedData(`${APP}/common/layouts/engine/a.lua`), false);
	assert.equal(Features.isSharedData(`${APP}/linux/layouts/data/a.json`), false);
});

test('the area of a source is its first folder that is no layer', () => {
	const area = (file) => Features.subAreaOf(`${APP}/${file}`, 'keyboard');
	assert.equal(area('windows/keyboard/network/adapters/a.ahk'), 'network');
	assert.equal(area('common/keyboard/engine/native/chords/deep/a.lua'), 'chords');
	assert.equal(area('linux/keyboard/deep/a.lua'), 'deep');
	for (const layer of ['engine', 'adapters', 'data', 'ui', 'native', 'ports'])
		assert.equal(area(`linux/keyboard/${layer}/a.lua`), null, layer);
	assert.equal(area('linux/keyboard/a.lua'), null);
	assert.equal(area('linux/layouts/deep/a.lua'), null);
});

test('an area narrows the tests of a feature only when some of them name it', () => {
	const files = [
		`${APP}/linux/tests/unit/keyboard/test_chords.lua`,
		`${APP}/linux/tests/unit/keyboard/test_keys.lua`,
		`${APP}/linux/tests/support/keyboard/chords.lua`
	];
	const of = (area) => Features.featureRunnableTests(files, 'linux', 'keyboard', area);
	assert.deepEqual(of(null), files.slice(0, 2));
	assert.deepEqual(of('chords'), files.slice(0, 1));
	assert.deepEqual(of('nothing'), files.slice(0, 2));
	assert.deepEqual(Features.featureRunnableTests(files, 'macos', 'keyboard', null), []);
});
