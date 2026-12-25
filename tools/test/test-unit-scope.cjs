// tools/test/test-unit-scope.cjs

/**
 * ==============================================================================
 * MODULE: Unit Test Scope Tests
 * DESCRIPTION:
 * Proves the per-test narrowing of a lane's Unit stage: a hotstrings-only
 * change runs only the hotstrings tests on each OS, in the rows that hold
 * them, while infrastructure, tools, test harness files, featureless sources
 * and uncovered changes keep every row.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { rel, expand } = require('#paths');
const UnitScope = require('../ci/unit-scope.cjs');
const Impact = require('../ci/change-impact.cjs');
const Features = require('./lib/change-features.cjs');

const ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
let checks = 0;
const refuses = (action) => {
	assert.throws(action);
	checks++;
};

// ==================================================
// ======= 1/ Rows read from each runner ============
// ==================================================

// The rows are each runner's own groups; the Lua integration group runs in
// its stage and is no Unit row. The static Lua matrices list them in order.
{
	const linux = UnitScope.allRows('linux');
	const macos = UnitScope.allRows('macos');
	const windows = UnitScope.allRows('windows');
	assert.ok(!linux.includes('integration') && !macos.includes('integration'));
	assert.ok(windows.includes('hotstrings-shortcuts') && windows.at(-1) === 'core');
	const workflow = (lane) =>
		fs.readFileSync(path.join(ROOT, rel('github.workflows', 'ci-' + lane + '.yml')), 'utf8');
	const linuxUnit = workflow('linux').split('\n  integration-linux:')[0];
	const linuxRows = [...linuxUnit.matchAll(/^ {10}- group: ([a-z_]+)$/gm)].map((m) => m[1]);
	assert.deepEqual(linuxRows, linux);
	assert.match(workflow('macos'), new RegExp('lot: \\[' + macos.join(', ') + '\\]'));
	checks++;
}
// A file belongs to the first group that declares it.
{
	const groups = UnitScope.parseLuaGroups(
		[
			'M.GROUPS = {',
			'\t{ name = "integration", prefixes = { "tests/unit/a/test_wired.lua" } },',
			'\t{ name = "meta", prefixes = { "tests/meta/" } },',
			'\t{ name = "input", prefixes = { "tests/unit/hotstrings/", "tests/unit/a/" } },',
			'\t{ name = "ui", prefixes = {} },',
			'}'
		].join('\n')
	);
	const lua = (file) => UnitScope.rowOf('linux', expand('{ergoptia.linux}/') + file, groups);
	assert.equal(lua('tests/unit/hotstrings/test_x.lua'), 'input');
	assert.equal(lua('tests/unit/menu/test_x.lua'), 'ui');
	assert.equal(lua('tests/meta/test_x.lua'), 'meta');
	assert.equal(lua('tests/unit/a/test_wired.lua'), null);
	assert.deepEqual(UnitScope.allRows('linux', groups), ['meta', 'input', 'ui']);
	refuses(() =>
		UnitScope.parseLuaGroups('M.GROUPS = {\n\t{ name = "a", prefixes = { "x/" } },\n}')
	);
	const ahk = UnitScope.parseAhkGroups(
		[
			'global TEST_MODULE_GROUPS := [',
			'\t["meta", "^meta/"],',
			'\t["hotstrings-shortcuts", "^unit/(hotstrings|shortcuts/engine(?!/take_note/))/"],',
			'\t["core", "^unit/"]',
			']'
		].join('\n')
	);
	const win = (file) => UnitScope.rowOf('windows', expand('{ergoptia.windows}/tests/') + file, ahk);
	assert.equal(win('unit/hotstrings/test_x.ahk'), 'hotstrings-shortcuts');
	assert.equal(win('unit/shortcuts/engine/take_note/test_x.ahk'), 'core');
	assert.equal(win('Meta/Test_X.ahk'), 'meta');
	refuses(() => win('other/test_x.ahk'));
	refuses(() => UnitScope.parseAhkGroups('global OTHER := []'));
	checks++;
}

// Each lane hands a scoped row's list to its runner: the Lua runners read it
// from ERGOPTI_TEST_FILES (so the qualified command line stays the reviewed
// one), the AutoHotkey row passes --files; each row asks unit-scope.cjs first.
{
	for (const lane of ['linux', 'macos']) {
		const runner = fs.readFileSync(
			path.join(ROOT, Features.APP_ROOT, lane, 'tests', 'run.lua'),
			'utf8'
		);
		assert.match(runner, /os\.getenv\("ERGOPTI_TEST_FILES"\)/, lane + ' runner');
		const workflow = fs.readFileSync(
			path.join(ROOT, rel('github.workflows', 'ci-' + lane + '.yml')),
			'utf8'
		);
		assert.ok(
			workflow.includes('ERGOPTI_TEST_FILES: ${{ steps.unit-scope.outputs.files }}'),
			lane + ' workflow'
		);
		assert.ok(workflow.includes(`node ${rel('tools.ci')}/unit-scope.cjs row ` + lane + ' '), lane);
	}
	const windows = fs.readFileSync(
		path.join(ROOT, rel('github.workflows', 'ci-windows.yml')),
		'utf8'
	);
	assert.ok(windows.includes('module: ${{ fromJSON(inputs.unit_scope).rows }}'));
	assert.ok(windows.includes('UNIT_FILES: ${{ steps.unit-scope.outputs.files }}'));
	assert.ok(windows.includes('--module=$env:ERGOPTI_AHK_MODULE$filesArgument'));
	checks++;
}
// A row's decision: a full scope runs it whole, a scoped one runs its list or
// nothing; a malformed input refuses.
{
	const os = require('node:os');
	const list = path.join(os.tmpdir(), 'unit-scope-row-' + process.pid + '.txt');
	const input = (value) => JSON.stringify(value);
	const full = input({ mode: 'full', rows: UnitScope.everyRow('linux'), whole: [], files: [] });
	assert.deepEqual(
		[
			UnitScope.rowDecision('linux', 'meta', full, list).run,
			UnitScope.rowDecision('linux', 'meta', full, list).files
		],
		[true, '']
	);
	const scoped = input({
		mode: 'scoped',
		rows: ['input', 'ui', 'alpine'],
		whole: ['ui', 'alpine'],
		files: ['tests/unit/hotstrings/test_a.lua']
	});
	// A row an older run left red runs whole beside a row that runs its files.
	for (const row of ['ui', 'alpine'])
		assert.deepEqual(
			[
				UnitScope.rowDecision('linux', row, scoped, list).run,
				UnitScope.rowDecision('linux', row, scoped, list).files
			],
			[true, '']
		);
	assert.equal(UnitScope.rowDecision('linux', 'debian', scoped, list).run, false);
	assert.equal(UnitScope.rowDecision('linux', 'meta', scoped, list).run, false);
	const runs = UnitScope.rowDecision('linux', 'input', scoped, list);
	assert.equal(runs.files, list);
	assert.equal(fs.readFileSync(list, 'utf8'), 'tests/unit/hotstrings/test_a.lua\n');
	fs.rmSync(list, { force: true });
	checks++;
	refuses(() => UnitScope.rowDecision('linux', 'other', scoped, list));
	refuses(() => UnitScope.rowDecision('linux', 'meta', '', list));
	refuses(() =>
		UnitScope.rowDecision(
			'linux',
			'meta',
			input({ mode: 'full', rows: ['meta'], whole: [], files: [] }),
			list
		)
	);
	refuses(() =>
		UnitScope.rowDecision(
			'linux',
			'input',
			input({ mode: 'scoped', rows: ['input'], whole: [], files: ['../x.lua'] }),
			list
		)
	);
	refuses(() =>
		UnitScope.rowDecision(
			'linux',
			'input',
			input({ mode: 'scoped', rows: ['input'], whole: [], files: [], extra: 1 }),
			list
		)
	);
	refuses(() =>
		UnitScope.rowDecision(
			'linux',
			'input',
			input({ mode: 'scoped', rows: ['input'], whole: ['ui'], files: [] }),
			list
		)
	);
}

// A mode no planner writes must not be read as a narrowed scope, which skips rows.
refuses(() =>
	UnitScope.rowDecision(
		'linux',
		'meta',
		JSON.stringify({ mode: 'partial', rows: ['input'], whole: [], files: [] }),
		'unused'
	)
);

// ==================================================
// ======= 2/ The rails =============================
// ==================================================

const FEATURES = ['hotstrings', 'settings'];
const port = {
	domains: FEATURES,
	closure: { windows: new Set(), macos: new Set(), linux: new Set() },
	named: () => false,
	siteClosure: new Set(),
	siteRead: () => false
};
const plan = (files) => Impact.planImpact(files, port);
const groups = UnitScope.driverGroups('linux');
const hotstringsTest = expand('{ergoptia.linux}/tests/unit/hotstrings/engine/test_fixture.lua');
const select =
	(tests, unscoped = []) =>
	() => ({
		tests: new Map(Impact.LANES.map((lane) => [lane, new Set(lane === 'linux' ? tests : [])])),
		unscoped: new Map(Impact.LANES.map((lane) => [lane, lane === 'linux' ? unscoped : []]))
	});
const scope = (files, selection = select([hotstringsTest])) =>
	UnitScope.unitScope('linux', plan(files), selection, groups);

// A feature source narrows to the rows of its tests.
{
	const result = scope([expand('{ergoptia.linux}/hotstrings/engine/expander.lua')]);
	assert.equal(result.mode, 'scoped');
	assert.deepEqual(result.rows, ['input']);
	assert.deepEqual(result.files, ['tests/unit/hotstrings/engine/test_fixture.lua']);
	assert.equal(UnitScope.summary(result), 'scoped:input');
	checks++;
}
// Every other change keeps the complete suite, and says why.
for (const [files, why, selection] of [
	[['package-lock.json'], /shared infrastructure/],
	[[rel('github.workflows', 'ci-linux.yml')], /workflow file the lane reads/],
	[[expand('{ergoptia.linux}/init.lua')], /belongs to no feature/],
	[[expand('{ergoptia.linux}/tests/support/module_groups.lua')], /test harness or support/],
	[[expand('{ergoptia.linux}/hotstrings/engine/x.lua')], /no test covers/, select([])],
	[
		[expand('{ergoptia.linux}/hotstrings/engine/x.lua')],
		/has no covering test/,
		select([hotstringsTest], ['x'])
	]
]) {
	const result = scope(files, selection);
	assert.equal(result.mode, 'full', files[0]);
	assert.match(result.reason, why);
	assert.deepEqual(result.rows, UnitScope.allRows('linux'));
	checks++;
}
// Data the lane's tests read runs those tests; data none of them reads runs
// nothing here, since Common checks it.
{
	const locale = [rel('i18n') + '/data/locales/fr.json'];
	assert.deepEqual(scope(locale).rows, ['input']);
	const unread = scope(locale, select([], locale));
	assert.equal(unread.mode, 'scoped');
	assert.deepEqual(unread.rows, []);
	checks++;
}
// A tool the lane runs keeps the complete suite.
{
	const tool = rel('tools.test', 'run-linux-fixture.cjs');
	const result = UnitScope.unitScope(
		'linux',
		Impact.planImpact([tool], { ...port, closure: { ...port.closure, linux: new Set([tool]) } }),
		select([hotstringsTest]),
		groups
	);
	assert.match(result.reason, /tools file the lane reads/);
	checks++;
}
// Summaries round-trip and refuse what no runner knows.
assert.deepEqual(UnitScope.parseSummary('scoped:meta,ui', ['meta', 'ui']), {
	mode: 'scoped',
	rows: ['meta', 'ui']
});
assert.deepEqual(UnitScope.parseSummary('scoped:', ['meta']).rows, []);
assert.equal(UnitScope.parseSummary('full', ['meta']).mode, 'full');
checks++;
refuses(() => UnitScope.parseSummary('scoped:other', ['meta']));
refuses(() => UnitScope.parseSummary('scoped:meta,meta', ['meta']));
refuses(() => UnitScope.parseSummary('partial', ['meta']));

// ==================================================
// ======= 3/ The real repository ===================
// ==================================================

// A change to the shared hotstrings rules runs only the hotstrings tests in each lane: every
// lane is scoped, its own hotstrings tests are all there, and what else it
// selects loads a hotstrings test helper (verify-change's rule, which narrows
// to the tests naming the changed catalogue).
{
	const Verify = require('./verify-change.cjs');
	const files = [expand('{ergoptia.shared}/hotstrings/data/magic_key.json')];
	const real = Impact.planImpact(files, Impact.repositoryPorts(files));
	const tracked = require('node:child_process')
		.execFileSync('git', ['ls-files', '-z', '--', Features.APP_ROOT], {
			maxBuffer: 64 * 1024 * 1024,
			cwd: ROOT,
			encoding: 'utf8'
		})
		.split('\0')
		.filter(Boolean);
	for (const lane of Impact.LANES) {
		assert.ok(real.lanes[lane], lane);
		const result = UnitScope.unitScope(lane, real, (changed) =>
			Verify.driverTestScope(changed, null)
		);
		assert.equal(result.mode, 'scoped', lane + ': ' + result.reason);
		assert.ok(result.rows.length < UnitScope.allRows(lane).length, lane + ' runs every row');
		const own = Features.featureRunnableTests(
			tracked,
			lane,
			'hotstrings',
			Features.subAreaOf(files[0], 'hotstrings')
		)
			.filter((file) => UnitScope.rowOf(lane, file, UnitScope.driverGroups(lane)) !== null)
			.map((file) => UnitScope.listedPath(lane, file));
		for (const file of own) assert.ok(result.files.includes(file), lane + ' misses ' + file);
		const runnable = tracked.filter((file) => Features.isRunnableTest(file, lane));
		assert.ok(result.files.length < runnable.length / 4, lane + ' selects most of its suite');
		checks++;
	}
}

// ==================================================
// ======= 4/ What a developer reads ================
// ==================================================

{
	const says = (action, message) => {
		assert.throws(action, { message });
		checks++;
	};
	says(
		() => UnitScope.parseAhkGroups('global OTHER := []'),
		'test_framework.ahk declares no TEST_MODULE_GROUPS.'
	);
	says(
		() => UnitScope.parseAhkGroups('global TEST_MODULE_GROUPS := [\n\t; none\n]'),
		'TEST_MODULE_GROUPS lists no category.'
	);
	says(() => UnitScope.parseLuaGroups('M.OTHER = {}'), 'module_groups.lua declares no M.GROUPS.');
	const catchAll = 'module_groups.lua must end with a catch-all group.';
	says(() => UnitScope.parseLuaGroups('M.GROUPS = {\n\t-- none\n}'), catchAll);
	assert.deepEqual(
		UnitScope.parseLuaGroups('M.GROUPS = {\n\t{ name = "all", prefixes = {} },\n}'),
		[{ name: 'all', prefixes: [] }]
	);
	const meta = [{ name: 'meta', pattern: /^meta\// }];
	says(
		() => UnitScope.rowOf('windows', expand('{ergoptia.windows}/tests/') + 'x/a.ahk', meta),
		'No test category declares x/a.ahk.'
	);

	assert.deepEqual(UnitScope.distroRows('macos'), []);
	assert.deepEqual(UnitScope.distroRows('windows'), []);
	assert.ok(UnitScope.distroRows('linux').length > 0);

	const windowsTest = expand('{ergoptia.windows}/tests/');
	assert.equal(UnitScope.listedPath('windows', windowsTest + 'unit/a.ahk'), 'unit/a.ahk');
	const linuxTest = expand('{ergoptia.linux}/');
	assert.equal(UnitScope.listedPath('linux', linuxTest + 'tests/a.lua'), 'tests/a.lua');
	says(
		() => UnitScope.listedPath('linux', 'elsewhere/a.lua'),
		'elsewhere/a.lua is not below ' + linuxTest
	);

	says(() => UnitScope.parseSummary('partial', ['meta']), 'Invalid unit scope: partial');
	assert.equal(UnitScope.summary({ mode: 'scoped', rows: ['meta', 'ui'] }), 'scoped:meta,ui');
}

// The reason of a lane's scope names the file, or the tests and their rows.
{
	const own = [
		{ name: 'integration', prefixes: ['tests/unit/wired/'] },
		{ name: 'input', prefixes: ['tests/unit/hotstrings/'] },
		{ name: 'ui', prefixes: [] }
	];
	const tests = ['tests/unit/menu/b.lua', 'tests/unit/hotstrings/a.lua'];
	const file = (name) => expand('{ergoptia.linux}/') + name;
	const source = file('hotstrings/engine/x.lua');
	const decide = (selected, unscoped) =>
		UnitScope.unitScope('linux', plan([source]), select(selected.map(file), unscoped), own);
	const both = decide(tests);
	assert.equal(both.reason, '2 test file(s) of input, ui cover the change');
	assert.deepEqual(both.rows, ['input', 'ui']);
	const integrationOnly = decide(['tests/unit/wired/test_c.lua']);
	assert.equal(integrationOnly.reason, '0 test file(s) of no Unit row cover the change');
	assert.deepEqual(integrationOnly.files, []);
	assert.equal(decide(tests, [source]).reason, source + ' has no covering test');
	assert.equal(scope(['package-lock.json']).reason, 'package-lock.json (shared infrastructure)');
	const workflow = rel('github.workflows', 'ci-linux.yml');
	assert.equal(scope([workflow]).reason, workflow + ' is a workflow file the lane reads');
	checks++;
}

console.log(`Unit test scope: ${checks} checks passed.`);
