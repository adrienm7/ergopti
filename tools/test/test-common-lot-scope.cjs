// tools/test/test-common-lot-scope.cjs

/**
 * ==============================================================================
 * MODULE: Common Lot Scope Tests
 * DESCRIPTION:
 * Holds what each Common lot runs for a set of changed files, and what a lot
 * job accepts as the scope it received: the planner writes it, the lots and the
 * verdict read it back, and a scope that runs less than planned is refused.
 *
 * ROOT CAUSE ENCODED:
 * Only a slow planner test reached these decisions, so a lot could be left out,
 * or a foreign scope accepted, with every quick check green.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Lots = require('../ci/scope/common-lots.cjs');
const Scope = require('../ci/scope/common-scope.cjs');
const Classes = require('../ci/scope/impact-classes.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');

const INVENTORY = loadInventory(REPO_ROOT);
const record = (file, more = {}) => ({ file, kind: 'code', ...more });
const plan = (...files) => ({ full: false, files });

function lotsNameTheirJobs() {
	const lots = Lots.lotsOf('refs/heads/dev');
	const stages = new Set();
	for (const { lot, suite, feature, job } of lots) {
		assert.ok(suite && feature, lot);
		// The job name GitHub shows, by which the verdict finds the lot.
		const [, stage, shown] = job.match(/^Common \/ (Unit|Integration) tests \((.+)\)$/);
		assert.equal(shown, lot);
		stages.add(stage);
	}
	assert.deepEqual([...stages].sort(), ['Integration', 'Unit']);
	assert.deepEqual(
		[...new Set(lots.map(({ suite }) => suite))],
		['js', 'properties', 'hotstrings-format', 'mutation-rehearsal']
	);
}

function jsLotsRunTheirSelectedChecks() {
	const runsOnLinux = (check) => !check.platforms || check.platforms.includes('linux');
	const elsewhere = INVENTORY.checks.find((check) => !runsOnLinux(check));
	const lot = { suite: 'js', feature: elsewhere.feature };
	const own = INVENTORY.checks.filter((check) => check.feature === lot.feature);
	const foreign = INVENTORY.checks.find((check) => check.feature !== lot.feature);
	const linux = own.filter(runsOnLinux);
	assert.ok(linux.length > 1);
	const selected = new Set([linux[0].id, elsewhere.id, foreign.id]);
	assert.deepEqual(Lots.lotScope(lot, plan(), selected), [linux[0].id]);
	const named = INVENTORY.checks.find((check) => check.platforms?.includes('linux'));
	assert.deepEqual(
		Lots.lotScope({ suite: 'js', feature: named.feature }, plan(), new Set([named.id])),
		[named.id]
	);
	assert.deepEqual(Lots.lotScope(lot, plan(), new Set()), []);
	assert.equal(Lots.lotScope(lot, { full: true, files: [] }, new Set()), Scope.FULL);
	const shared = plan(record('a.md'), record('b', { common: true }));
	assert.equal(Lots.lotScope(lot, shared, new Set()), Scope.FULL);
}

function otherLotsFollowTheFilesTheyCover() {
	const scope = (suite, ...files) => Lots.lotScope({ suite }, plan(...files), new Set());
	for (const file of ['a/hotstrings/b.toml', 'a/format_toml.py'])
		assert.equal(scope('hotstrings-format', record('x.cjs'), record(file)), Scope.FULL, file);
	for (const file of ['a/hotstrings/b.json', 'a/other.toml', 'a/format_toml.pyc'])
		assert.deepEqual(scope('hotstrings-format', record(file)), [], file);
	const code = ['c.js', 'c.cjs', 'c.mjs', 'c.ts', 'd.json', 'd.toml', 'd.yaml', 'd.yml', 'c.py'];
	for (const file of [...code, 'c.sh'].map((name) => `a/${name}`))
		for (const suite of ['properties', 'mutation-rehearsal'])
			assert.equal(scope(suite, record('a.md'), record(file)), Scope.FULL, file);
	const baseline = rel('tools.lint', 'baselines/code-quality-baseline.json');
	assert.ok(Classes.BASELINE.test(baseline));
	const still = ['a/c.md', 'a/c.jsx', 'a/test/c.js', 'a/tests/c.js', 'a/locales/c.json', baseline];
	for (const file of still) assert.deepEqual(scope('properties', record(file)), [], file);
	for (const kind of ['docs', 'site', 'settings', 'driver', 'data'])
		assert.deepEqual(scope('properties', record('a/c.js', { kind })), [], kind);
}

function scopesCloseOverEveryLot() {
	const receipt = Scope.RECEIPT_FEATURE;
	assert.equal(receipt, 'test-infrastructure');
	assert.deepEqual(
		Scope.scopeOf({ a: Scope.FULL, [receipt]: [] }),
		{ mode: 'full', lots: {} },
		'the lot that writes the receipt is never left out'
	);
	assert.deepEqual(Scope.fullScope(), { mode: 'full', lots: {} });
	const narrowed = Scope.scopeOf({ a: [], [receipt]: ['one'] });
	assert.deepEqual(narrowed, { mode: 'scoped', lots: { a: [], [receipt]: ['one'] } });
	assert.equal(Scope.scopeOf({ a: [], [receipt]: [] }).lots[receipt], Scope.FULL);
	assert.equal(Scope.summary(Scope.fullScope()), 'full');
	assert.match(Scope.summary(narrowed), /^scoped:[a-f0-9]{64}$/);
	const other = { mode: 'scoped', lots: { a: ['one'], [receipt]: ['one'] } };
	assert.notEqual(Scope.summary(other), Scope.summary(narrowed));
	assert.deepEqual(Scope.decisionOf(narrowed, 'a'), { run: false, checks: [] });
	assert.deepEqual(Scope.decisionOf(narrowed, receipt), { run: true, checks: ['one'] });
	assert.deepEqual(Scope.decisionOf(Scope.fullScope(), 'a'), { run: true, checks: null });
	const part = { mode: 'scoped', lots: { a: Scope.FULL } };
	assert.deepEqual(Scope.decisionOf(part, 'a'), { run: true, checks: null });
}

function aForeignScopeIsRefused() {
	const inventory = {
		checks: [
			{ id: 'one', feature: 'a' },
			{ id: 'two', feature: 'b' }
		]
	};
	const read = (value) => Scope.readScope(JSON.stringify(value), inventory, ['b', 'a']);
	const good = { mode: 'scoped', lots: { a: ['one'], b: 'full' } };
	assert.deepEqual(read(good), good);
	assert.deepEqual(read(Scope.fullScope()), Scope.fullScope());
	for (const value of [{ mode: 'full' }, { ...good, extra: 1 }, { lots: {}, mode: 'full' }])
		assert.throws(() => read(value), /^Error: The Common scope has unknown or missing keys\.$/);
	const once = /^Error: The Common scope does not decide every lot exactly once\.$/;
	for (const value of [
		{ mode: 'full', lots: { a: 'full' } },
		{ mode: 'narrow', lots: good.lots },
		{ mode: 'scoped', lots: {} },
		{ mode: 'scoped', lots: { a: [] } },
		{ mode: 'scoped', lots: { a: [], b: [], c: [] } }
	])
		assert.throws(() => read(value), once, JSON.stringify(value));
	for (const checks of [['two'], ['one', 'nothing'], 'one', 'none'])
		assert.throws(
			() => read({ mode: 'scoped', lots: { a: checks, b: [] } }),
			/^Error: The Common scope of a names a check it does not hold\.$/,
			JSON.stringify(checks)
		);
}

lotsNameTheirJobs();
jsLotsRunTheirSelectedChecks();
otherLotsFollowTheFilesTheyCover();
scopesCloseOverEveryLot();
aForeignScopeIsRefused();
console.log('PASS common lots: what each runs, and what a lot job accepts');
