// tools/test/test-ci-part-decisions.cjs

/**
 * ==============================================================================
 * MODULE: CI Part Decision Tests
 * DESCRIPTION:
 * Holds what a narrowed run does with each part from its past proof and the
 * changes since: run it whole, run its listed tests, or leave it out, and the
 * reason a developer reads for it.
 *
 * ROOT CAUSE ENCODED:
 * Only a slow planner test on the real repository reached these decisions, so a
 * red or unproven part could be left out with every quick check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Parts = require('../ci/scope/part-plan.cjs');
const CommonScope = require('../ci/scope/common-scope.cjs');
const UnitScope = require('../ci/scope/unit-scope.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const BASE = 'a'.repeat(40);
const SHORT = 'a'.repeat(12);
// Tests of the core and meta rows, by the prefixes of the Linux groups.
const CORE_TEST = 'tests/unit/platform/test_z.lua';
const META_TEST = 'tests/meta/test_a.lua';
const OTHER = 'b'.repeat(40);
const proven = (base = BASE) => ({ base, red: null });
const unproven = () => ({ base: null, red: null });
const red = (job = 'Some job') => ({
	base: BASE,
	red: { run: '7', job, conclusion: 'failure' }
});
const changes = (more = {}) => ({
	files: [{ file: 'a' }, { file: 'b' }],
	lanes: {},
	tail: {},
	reasons: {},
	...more
});
const SINCE = `2 file(s) since ${SHORT}`;

function partsAreNamedByTheirJobs() {
	const lots = [{ feature: 'menus', job: 'Common / Unit tests (Menus)' }];
	const parts = Parts.runParts(lots);
	const rows = ['windows', 'macos', 'linux'].flatMap((lane) =>
		UnitScope.everyRow(lane).map((row) => `${lane}:${row}`)
	);
	assert.deepEqual(
		Object.keys(parts).sort(),
		[...rows, 'windows', 'macos', 'linux', 'common:menus', 'site', 'android', 'ios'].sort()
	);
	assert.equal(parts['macos:core'].proof, 'macOS / Unit tests (core)');
	assert.ok(parts['macos:core'].red('macOS / Unit tests (core)'));
	assert.ok(!parts['macos:core'].red('macOS / Unit tests (core) x'));
	assert.equal(parts.linux.proof, 'Linux / Verdict (All mandatory results)');
	const stages = ['Integration tests', 'E2E tests', 'Build', 'Install and launch'];
	for (const stage of stages) {
		assert.ok(parts.windows.red(`Windows / ${stage} (x)`), stage);
		assert.ok(!parts.windows.red(`Common / ${stage} (x)`), stage);
		assert.ok(!parts.windows.red(`Old Windows / ${stage} (x)`), stage);
	}
	assert.ok(!parts.windows.red('Windows / Unit tests (meta)'));
	assert.ok(!parts.windows.red('Windows / Verdict (All mandatory results)'));
	assert.equal(parts['common:menus'].proof, lots[0].job);
	assert.ok(parts['common:menus'].red(lots[0].job));
	assert.equal(parts.site.proof, Parts.SITE_BASELINE_JOB);
	assert.equal(Parts.SITE_BASELINE_JOB, 'Common / Install and launch (Site accessibility judge)');
	for (const stage of ['E2E tests', 'Build', 'Install and launch'])
		assert.ok(parts.site.red(`Common / ${stage} (x)`), stage);
	assert.ok(!parts.site.red('Common / Integration tests (x)'));
	assert.ok(!parts.site.red('Linux / Build (x)'));
	assert.ok(!parts.site.red('Old Common / Build (x)'));
	assert.deepEqual(Object.keys(Parts.LANE_TITLES), ['windows', 'macos', 'linux']);
}

function aPartStandsOnItsProof() {
	const none = () => assert.fail('no plan is needed');
	assert.deepEqual(Parts.standing(red('J'), none), {
		whole: true,
		plan: null,
		reason: 'red since run 7 (J: failure)'
	});
	assert.deepEqual(Parts.standing(unproven(), none), {
		whole: true,
		plan: null,
		reason: 'no recent dev run proves it green'
	});
	assert.deepEqual(
		Parts.standing(proven(), () => null),
		{ whole: true, plan: null, reason: `HEAD does not descend from ${SHORT}` }
	);
	assert.deepEqual(
		Parts.standing(proven(), () => changes({ files: [] })),
		{ whole: false, plan: null, reason: `no change since ${SHORT}` }
	);
	const plan = changes();
	assert.deepEqual(
		Parts.standing(proven(), (base) => (assert.equal(base, BASE), plan)),
		{ whole: false, plan, reason: SINCE }
	);
}

/** Plans the Linux lane, every row on the same proof unless named apart. */
function lane({ rows = {}, row = proven(), tail = proven(), plan = changes(), scope } = {}) {
	const scoped = [];
	const decided = Parts.planLane('linux', {
		rowEntry: (name) => rows[name] || row,
		tailEntry: tail,
		planOf: (base) => (base === BASE ? plan : changes({ files: [] })),
		unitScope: (name, given, base) => {
			scoped.push([name, base]);
			assert.equal(given, plan);
			return scope;
		}
	});
	return { decided, scoped };
}

const EVERY = UnitScope.everyRow('linux');
const DISTROS = UnitScope.distroRows('linux');

function anUnprovenOrRedLaneRunsWhole() {
	const whole = lane({ row: unproven(), tail: unproven() }).decided;
	assert.equal(whole.runs, true);
	assert.equal(whole.tail, true);
	assert.equal(whole.scope.mode, 'full');
	assert.deepEqual(whole.scope.rows, EVERY);
	assert.equal(
		whole.reason,
		`${EVERY.join(', ')}, later stages: no recent dev run proves it green`
	);
	assert.deepEqual(whole.reds, []);
	const failed = lane({ rows: { core: red('Core job') }, tail: red('Tail job') });
	assert.deepEqual(failed.decided.reds, ['Core job', 'Tail job']);
	assert.deepEqual(failed.decided.scope.whole, ['core']);
	assert.equal(failed.decided.tail, true);
	assert.equal(
		failed.decided.reason,
		'core: red since run 7 (Core job: failure); later stages: red since run 7 (Tail job: failure)'
	);
}

function aGreenLaneNothingReachesIsLeftOut() {
	const still = lane({ plan: changes({ files: [] }) });
	assert.equal(still.decided.runs, false);
	assert.equal(still.decided.tail, false);
	assert.equal(still.decided.reason, `not affected (no change since ${SHORT})`);
	assert.deepEqual(still.scoped, []);
	const elsewhere = lane({ plan: changes({ lanes: { windows: true } }) });
	assert.equal(elsewhere.decided.runs, false);
	assert.equal(elsewhere.decided.reason, `not affected (${SINCE})`);
	assert.deepEqual(elsewhere.scoped, []);
}

function aChangeRunsTheRowsThatCoverIt() {
	const plan = changes({ lanes: { linux: true }, reasons: { linux: 'x is read by the lane' } });
	const scope = {
		mode: UnitScope.SCOPED,
		reason: '2 test file(s) of core cover the change',
		rows: ['meta', 'core', ...DISTROS],
		files: [CORE_TEST, META_TEST, CORE_TEST]
	};
	const narrowed = lane({ plan, scope });
	assert.deepEqual(narrowed.scoped, [['linux', BASE]], 'one scope answers every row of a base');
	assert.deepEqual(narrowed.decided.scope.rows, ['meta', 'core']);
	assert.deepEqual(narrowed.decided.scope.whole, []);
	assert.deepEqual(narrowed.decided.scope.files, [META_TEST, CORE_TEST]);
	assert.equal(narrowed.decided.tail, false);
	assert.equal(narrowed.decided.runs, true);
	// A narrowed row says why the lane is reached, a broadened one why it runs whole.
	assert.equal(narrowed.decided.reason, `meta, core: ${plan.reasons.linux} — ${SINCE}`);
	const full = { mode: UnitScope.FULL, reason: 'x', rows: ['ui'], files: ['ignored'] };
	const broad = lane({ plan, scope: full, rows: { core: unproven() } }).decided;
	const rowsOfLane = EVERY.filter((row) => !DISTROS.includes(row));
	assert.deepEqual(broad.scope.whole, rowsOfLane);
	assert.deepEqual(broad.scope.files, []);
	const covered = rowsOfLane.filter((row) => row !== 'core');
	assert.equal(
		broad.reason,
		`${covered.join(', ')}: x — ${SINCE}; core: no recent dev run proves it green`
	);
	const other = lane({ plan, scope, rows: { core: proven(OTHER) } });
	assert.deepEqual(other.scoped, [['linux', BASE]], 'a base without changes asks for no scope');
	assert.deepEqual(other.decided.scope.files, [META_TEST], 'a proven row leaves its files out');
}

function theLaterStagesRunWithTheSourceTests() {
	const reaching = changes({ tail: { linux: 'the build reads it' } });
	const alone = lane({ plan: reaching }).decided;
	assert.equal(alone.tail, true);
	assert.deepEqual(alone.scope.whole, ['meta']);
	assert.equal(alone.reason, `later stages: the build reads it — ${SINCE}`);
	const beside = lane({ plan: reaching, rows: { core: unproven() } }).decided;
	assert.deepEqual(beside.scope.whole, ['core']);
	const plan = changes({ lanes: { linux: true }, tail: { linux: 'why' } });
	const scope = { mode: UnitScope.SCOPED, reason: 'r', rows: ['ui'], files: ['u.lua'] };
	assert.deepEqual(lane({ plan, scope }).decided.scope.whole, []);
	const both = lane({ plan, scope, rows: { core: unproven() } }).decided;
	assert.deepEqual(both.scope.whole, ['core'], 'the source tests only run when nothing else does');
}

function theCommonLotsFollowTheirOwnProofs() {
	const inventory = loadInventory(REPO_ROOT);
	const check = inventory.checks.find((each) => each.feature === 'menus' && !each.platforms);
	const lot = (name, feature, suite = 'properties') => ({ lot: name, feature, suite });
	const lots = [
		lot('Red', 'red'),
		lot('New', 'new'),
		lot('Still', 'still'),
		lot('Code', 'code'),
		lot('Format', 'format', 'hotstrings-format'),
		lot('Menus', 'menus', 'js')
	];
	const code = changes({ files: [{ file: 'a/b.cjs', kind: 'code' }] });
	const entries = {
		red: red('Red job'),
		new: unproven(),
		still: proven(OTHER),
		code: proven(),
		format: proven(),
		menus: proven()
	};
	const selections = [];
	const result = Parts.planCommon(lots, {
		lotEntry: (feature) => entries[feature],
		planOf: (base) => (base === BASE ? code : changes({ files: [] })),
		checksOf: (plan, base) => {
			selections.push([plan, base]);
			return new Set([check.id]);
		}
	});
	assert.deepEqual(selections, [[code, BASE]], 'one selection answers every lot of a base');
	assert.deepEqual(
		result.scope,
		CommonScope.scopeOf({
			red: 'full',
			new: 'full',
			still: [],
			code: 'full',
			format: [],
			menus: [check.id]
		})
	);
	assert.deepEqual(result.reds, ['Red job']);
	assert.deepEqual(result.reasons, [
		'Red: whole, red since run 7 (Red job: failure)',
		'New: whole, no recent dev run proves it green',
		`Code: whole, 1 file(s) since ${SHORT}`,
		`Menus: 1 check(s), 1 file(s) since ${SHORT}`
	]);
	assert.deepEqual(result.left, ['Still', 'Format'], 'each lot left out is named');
}

/** What a branch asks of each red part of dev: does this run hold that job? */
function aPartRunsWhenItsJobDoes() {
	const none = { runs: false, tail: false, scope: { rows: EVERY } };
	const plan = {
		lanes: {
			windows: none,
			macos: none,
			linux: { runs: true, tail: false, scope: { rows: ['core'] } }
		},
		site: { runs: false },
		android: { runs: true },
		ios: { runs: false },
		common: { scope: CommonScope.scopeOf({ menus: [], code: 'full', still: ['a'] }) }
	};
	const expected = {
		'windows:core': false,
		windows: false,
		'linux:core': true,
		'linux:meta': false,
		linux: false,
		site: false,
		android: true,
		ios: false,
		'common:menus': false,
		'common:code': true,
		'common:still': true
	};
	for (const [part, runs] of Object.entries(expected))
		assert.equal(Parts.partRuns(part, plan), runs, part);
	plan.lanes.linux.tail = true;
	assert.equal(Parts.partRuns('linux', plan), true);
}

partsAreNamedByTheirJobs();
aPartStandsOnItsProof();
anUnprovenOrRedLaneRunsWhole();
aGreenLaneNothingReachesIsLeftOut();
aChangeRunsTheRowsThatCoverIt();
theLaterStagesRunWithTheSourceTests();
theCommonLotsFollowTheirOwnProofs();
aPartRunsWhenItsJobDoes();
console.log('PASS CI parts: each runs on its own proof and the changes since');
