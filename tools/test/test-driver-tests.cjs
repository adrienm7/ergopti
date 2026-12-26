// tools/test/test-driver-tests.cjs

/**
 * ==============================================================================
 * MODULE: Driver Tests Beside Their Module — Tests
 * DESCRIPTION:
 * Pins driver-tests.cjs: a test a module keeps has one name for the
 * runners and one tracked place, each found from the other, and it counts for
 * the feature, the lane and the --files list as a test of the driver's folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { rel, REPO_ROOT } = require('#paths');
const { TREES_REL } = require('../lib/paths.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const {
	keptPath,
	runnerPath,
	windowsSuite,
	windowsTestName
} = require('../lib/drivers/driver-tests.cjs');
const Features = require('./lib/change-features.cjs');
const Verify = require('./verify-change.cjs');
const UnitScope = require('../ci/scope/unit-scope.cjs');

const KEPT = `${rel('packages')}/group/two-words/tests/linux/unit/engine/test_a.lua`;
const NAMED = `${TREES_REL}/linux/tests/unit/two_words/engine/test_a.lua`;

test('a kept test and its runner name lead to each other', (context) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'driver-tests-'));
	context.after(() => fs.rmSync(root, { recursive: true, force: true }));
	fs.mkdirSync(path.join(root, path.dirname(KEPT)), { recursive: true });
	fs.writeFileSync(path.join(root, KEPT), '');
	assert.equal(runnerPath(KEPT), NAMED);
	assert.equal(keptPath(NAMED, root), KEPT);
	const absent = NAMED.replace('test_a', 'test_b');
	assert.equal(keptPath(absent, root), absent, 'a test no module keeps stays where it is');
});

test('every other path passes through unchanged', () => {
	for (const file of [
		NAMED,
		`${rel('packages')}/group/two-words/tests/common/unit/a.test.cjs`,
		`${rel('packages')}/group/two-words/tests/linux/unit/python/test_a.py`,
		`${rel('packages')}/group/two-words/src/linux/engine/a.lua`
	])
		assert.equal(runnerPath(file), file);
});

test('a report names a kept Windows test as the runner does, from any checkout', () => {
	for (const [file, name] of [
		[
			'Z:\\w\\packages\\features\\two-words\\tests\\windows\\unit\\a\\test_x.ahk',
			'unit/two_words/a/test_x.ahk'
		],
		[`D:/a/${TREES_REL}/windows/tests/meta/test_y.ahk`, 'meta/test_y.ahk']
	])
		assert.equal(windowsTestName(file), name);
});

test('the runner loads what the kept Windows tests share, before the tests', () => {
	const kept = gitPaths(REPO_ROOT, ['ls-files', '-z', '--', rel('packages')])
		.filter((file) => file.endsWith('.ahk') && runnerPath(file) !== file)
		.map((file) => windowsTestName(path.join(REPO_ROOT, file)));
	const loaded = [...windowsSuite().matchAll(/^#Include (unit\/\S+)$/gm)].map(([, name]) => name);
	const modules = loaded.slice(-kept.length);
	assert.deepEqual([...modules].sort(), kept.sort());
	const firstTest = modules.findIndex((name) => /\/test_[^/]+$/.test(name));
	assert.ok(firstTest > 0 && modules.slice(firstTest).every((name) => /\/test_[^/]+$/.test(name)));
});

test('a changed file the tests of a module share runs the tests that name it', () => {
	const helper = `${rel('packages')}/features/apps/tests/linux/unit/clone_plan.lua`;
	assert.ok(fs.existsSync(path.join(REPO_ROOT, helper)), `${helper} moved: name another one`);
	assert.ok(Features.driverTestHelpers([helper], 'linux').includes(helper));
	const linux = Verify.selectGates([helper]).get('linux');
	assert.ok(linux.files.some((file) => /\/apps\/tests\/linux\/unit\/test_/.test(file)));
});

test('the kept tests of the repository are run and scoped like the others', () => {
	const kept = gitPaths(REPO_ROOT, ['ls-files', '-z', '--', rel('packages')]).filter(
		(file) => runnerPath(file) !== file && /\/test_[^/]+$/.test(file)
	);
	assert.ok(kept.length > 0, 'no module keeps a driver test: this check would prove nothing');
	const planned = new Set();
	for (const file of kept) {
		const [, lane] = /\/tests\/(windows|macos|linux)\/unit\//.exec(file);
		assert.ok(Features.isRunnableTest(file, lane), file);
		assert.equal(keptPath(runnerPath(file)), file);
		assert.ok(UnitScope.rowOf(lane, file, UnitScope.driverGroups(lane)) !== undefined, file);
		const [, module] = new RegExp(`^${rel('packages')}/[^/]+/([^/]+)/`).exec(file);
		// Planning a change costs seconds: one test per module and system stands for the rest.
		if (planned.has(`${lane} ${module}`)) continue;
		planned.add(`${lane} ${module}`);
		// Nothing else would run it: a kept test sits outside the application's trees.
		const gates = [...Verify.selectGates([file])];
		const ran = gates.flatMap(([gate, { files }]) => (Verify.DRIVER_OF_GATE[gate] ? files : []));
		assert.ok(ran.includes(file), `a change of ${file} runs it in its driver suite`);
		const source = `${TREES_REL}/${lane}/${module.replaceAll('-', '_')}/source.lua`;
		const scope = Verify.driverTestScope([source], () => '').tests.get(lane);
		assert.ok(scope.has(file), `a source of the module runs ${file}`);
	}
});
