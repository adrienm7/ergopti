// tools/test/test-driver-files-single-list.cjs

/**
 * ==============================================================================
 * MODULE: Driver Files Are Listed In One Place — Gate
 * DESCRIPTION:
 * Refuses a check that reads the unit tests of a driver after listing them with
 * its own code. driver-files.cjs lists them, so a test kept elsewhere than the
 * driver's tests folder stays read by every check.
 *
 * FEATURES & RATIONALE:
 * 1. Which checks read those tests is observed, not declared: check-scans.json
 *    records every file each check opened under strace, whatever program did it.
 * 2. Such a check must reach the shared list, and its own script must neither walk
 *    folders nor ask Git for some of them.
 * 3. A Lua or AutoHotkey test that scans the suite is held to the same rule: Lua
 *    asks tests.lua.core_lifecycle.driver_tests, AutoHotkey its TEST_REGISTRY.
 * 4. A check that has no need of it is named below with why; an entry the gate no
 *    longer needs is refused too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const { rel, REPO_ROOT } = require('#paths');
const { filesUnder, trackedUnder } = require('../lib/drivers/driver-files.cjs');
const { isRecordedRead } = require('./lib/check-scans.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');

const SHARED_LIST = rel('tools.lib', 'drivers/driver-files.cjs');
const EXTENSION_OF = {
	'ergoptia.windows': 'ahk',
	'ergoptia.macos': 'lua',
	'ergoptia.linux': 'lua'
};

const WHOLE = 'reads every tracked file of the repository, wherever a test is kept';
const COPIES = 'copies a driver as a package or a checkout holds it, without judging its tests';
const SPAWNS = 'runs a script that this gate already holds to the shared list';
const ONE_FOLDER = 'lists one known folder that holds no unit test';
const INCLUDES = 'follows the #Include lines of the runner, which name every test it runs';
const OWN_CHECK = 'compares the shared rule with what Git holds, so it cannot ask that rule';
/** The checks that read driver tests without the shared list, and why. */
const EXEMPT = new Map([
	['driver-tests', OWN_CHECK],
	['js-0019', SPAWNS],
	['js-0028', COPIES],
	['js-0031', COPIES],
	['js-0034', SPAWNS],
	['js-0099', COPIES],
	['js-0115', ONE_FOLDER],
	['js-0177', COPIES],
	['js-0189', COPIES],
	['js-0190', COPIES],
	['js-0191', COPIES],
	['js-0199', COPIES],
	['js-0227', SPAWNS],
	['js-0239', COPIES],
	['js-0268', ONE_FOLDER],
	['js-0271', COPIES],
	['js-0280', WHOLE],
	['js-0281', SPAWNS],
	['js-0512', WHOLE],
	['js-0514', WHOLE],
	['js-0516', SPAWNS],
	['js-0558', WHOLE],
	['js-0560', WHOLE],
	['js-linux-install-sandbox-2', COPIES],
	['js-linux-install-sandbox-3', COPIES],
	['js-linux-install-sandbox-4', COPIES],
	['js-linux-layout-bom-gate', WHOLE],
	['js-linux-private-runner-output', COPIES],
	['accepted-advisories', WHOLE],
	['convention-lint', SPAWNS],
	['corpus-replayed', WHOLE],
	['legacy-folder-names', WHOLE],
	// macos_tooltip_canvas_test.py assembles the application of its driver.
	['python-tool-tests-1', COPIES],
	['shipped-av-surface', WHOLE],
	['tools-ci-ci-av-surface-limits', SPAWNS],
	['visual-geometry', COPIES],
	['windows-receiving-census', INCLUDES]
]);

const LOCAL_MODULE = /(?:require\(\s*|\bfrom\s+)['"](\.{1,2}\/[^'"]+)['"]/g;
// A walk asks each entry's kind; a Git list of some folders gives them after "--".
const OWN_LIST = /readdirSync\([^;]*?withFileTypes|'ls-files'[^\]]*'--'/;

/** Every local module a script loads, itself included. */
function modulesOf(script, seen = new Set()) {
	const file = path.join(REPO_ROOT, script);
	if (seen.has(script) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return seen;
	seen.add(script);
	for (const [, name] of fs.readFileSync(file, 'utf8').matchAll(LOCAL_MODULE))
		modulesOf(path.posix.join(path.posix.dirname(script), name), seen);
	return seen;
}

/** Why a check may miss a test kept elsewhere, or null when it cannot. */
function problemOf(scripts, sourceOf, reaches) {
	if (!scripts.some(reaches)) return 'never loads the shared list';
	if (scripts.some((script) => OWN_LIST.test(sourceOf(script)))) return 'lists folders itself';
	return null;
}

const readSource = (script) => fs.readFileSync(path.join(REPO_ROOT, script), 'utf8');

test('a check that lists driver tests itself is refused', () => {
	const reaches = () => true;
	const problem = (source) => problemOf(['check.cjs'], () => source, reaches);
	// Written in two parts: this gate reads its own source as well.
	const walk = 'fs.readdir' + 'Sync(dir, { withFileTypes: true })';
	const list = "['ls-" + "files', '-z', '--', TREE]";
	assert.equal(problem(`for (const e of ${walk}) visit(e);`), 'lists folders itself');
	assert.equal(problem(`git(${list})`), 'lists folders itself');
	assert.equal(problem('filesUnder(dir)'), null);
	assert.equal(problem("gitPaths(ROOT, ['ls-files', '-z'])"), null);
	assert.equal(
		problemOf(
			['check.cjs'],
			() => '',
			() => false
		),
		'never loads the shared list'
	);
});

test('every check that reads driver tests takes them from the shared list', () => {
	const drivers = Object.entries(EXTENSION_OF);
	const readers = loadInventory(REPO_ROOT).checks.filter((check) =>
		drivers.some(([driver, extension]) =>
			isRecordedRead(check.id, `${rel(driver)}/tests/unit/core/test_new.${extension}`)
		)
	);
	assert.ok(readers.length > 50, `${readers.length} checks read driver tests: the record is empty`);
	const problems = new Map();
	for (const check of readers) {
		const scripts = check.args.filter((argument) => /\.(?:c|m)?js$/.test(argument));
		const problem = problemOf(scripts, readSource, (script) =>
			modulesOf(path.posix.normalize(script)).has(SHARED_LIST)
		);
		if (problem) problems.set(check.id, problem);
	}
	const refused = [...problems].filter(([id]) => !EXEMPT.has(id));
	assert.deepEqual(refused, [], `take the files from ${SHARED_LIST}`);
	const needless = [...EXEMPT.keys()].filter((id) => !problems.has(id));
	assert.deepEqual(needless, [], 'no longer needs its exemption');
});

// Naming the folder of the unit tests beside a listing of folders, in Lua.
const LUA_FOLDER = /["']tests\/unit["']/;
const LUA_LIST = /-type f|lfs\.dir|native_directory|runner_discovery|scandir|\/a-d/;
const AHK_LIST = /^\s*loop\s+files[^\n]*\\(?:tests|unit)\\/im;

// They stand in for the runner's own discovery, so they name what it lists.
const RUNNER_FAKES = ['core/runner_cli_child.lua', 'discovery_runner_probe.lua'].map((name) =>
	rel('ergoptia.macos', 'tests/support', name)
);

// The shared list of the AutoHotkey suite itself.
const AHK_SHARED_LIST = rel('ergoptia.windows', 'tests/support/module_test_files.ahk');

/** Whether a test of the suite lists the folders of the other tests. */
const listsTests = (source) =>
	(LUA_FOLDER.test(source) && LUA_LIST.test(source)) || AHK_LIST.test(source);

test('no test of a driver lists the folders of the other tests', () => {
	assert.ok(listsTests('local DIRS = { "tests/unit" }\nread("find x -type f")'));
	assert.ok(listsTests('\tloop files A_ScriptDir . "\\unit\\*.ahk", "R" {'));
	assert.ok(!listsTests('local DIRS = { "tests/unit" }'));
	const offenders = Object.keys(EXTENSION_OF).flatMap((driver) =>
		trackedUnder(['unit', 'meta', 'support'].map((name) => rel(driver, 'tests', name)))
			.filter((file) => fs.existsSync(path.join(REPO_ROOT, file)))
			.filter((file) => /\.(?:lua|ahk)$/.test(file) && listsTests(readSource(file)))
	);
	assert.deepEqual(
		offenders.sort(),
		[...RUNNER_FAKES, AHK_SHARED_LIST],
		'ask the shared list of the driver instead'
	);
});

test('the shared list gives what the disk and Git hold', () => {
	const folder = rel('ergoptia.linux', 'tests');
	const onDisk = filesUnder(path.join(REPO_ROOT, folder)).map((file) =>
		path.relative(REPO_ROOT, file).split(path.sep).join('/')
	);
	const tracked = trackedUnder([folder]);
	assert.ok(tracked.length > 1000);
	const listed = new Set(onDisk);
	assert.deepEqual(
		tracked.filter((file) => !listed.has(file) && fs.existsSync(path.join(REPO_ROOT, file))),
		[]
	);
	const skipped = filesUnder(path.join(REPO_ROOT, folder), (name) => name === 'unit');
	assert.ok(
		skipped.length > 0 && !skipped.some((file) => file.includes(`${path.sep}unit${path.sep}`))
	);
	assert.throws(() => filesUnder(path.join(REPO_ROOT, folder, 'absent')), { code: 'ENOENT' });
});
