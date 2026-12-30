// tools/test/ci_readers/js_edges.test.cjs

/**
 * ==============================================================================
 * MODULE: JavaScript Suite Edges Tests
 * DESCRIPTION:
 * The borders of the suite runner, of its inventory and of the verdict of its journals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const test = require('node:test');
const { rel } = require('../../lib/repo-paths.cjs');
const { loadInventory, selectChecks } = require('../lib/js-feature-inventory.cjs');
const { validateFeatureJournals } = require('../lib/js-feature-results.cjs');
const { run, says } = require('./support/suite_run.cjs');

test('the repository a hook names reaches no check', (t) => {
	const checks = [
		{
			id: 'look',
			feature: 'a',
			...says("console.log('GIT_DIR', process.env.GIT_DIR); process.exit(1)")
		}
	];
	const { stdout } = run(t, [], { checks, env: { GIT_DIR: '/hook/.git' } });
	assert.ok(stdout.includes('    GIT_DIR undefined\n'), stdout);
});

test('one check --only names and the lot does not hold is refused', (t) => {
	const { status, stderr } = run(t, ['--feature=alpha', '--only=red']);
	assert.equal(status, 1);
	assert.match(stderr, /Error: --only names checks this lot does not hold: red\n/);
});

test('a pool that breaks fails the run', (t) => {
	const { status, stdout, stderr } = run(t, ['--jobs=2'], { breaks: true });
	assert.equal(status, 1);
	assert.match(stderr, /^Error: the pool broke/);
	assert.doesNotMatch(stdout, /Slowest/);
});

test('a check that closed its input before it was given is judged by its end', (t) => {
	const checks = [{ id: 'a', feature: 'a', ...says('') }];
	const { status, stderr } = run(t, ['--jobs=2'], { checks, deaf: true });
	assert.deepEqual([status, stderr], [0, '']);
});

test('a check beside others is timed from its own start', (t) => {
	const checks = [{ id: 'a', feature: 'a', ...says('') }];
	const { journal } = run(t, ['--jobs=2'], { checks, clock: [0, 100, 7] });
	assert.equal(journal.find(({ type }) => type === 'result').duration_ms, 7);
});

const CHECK = { name: 'n', cmd: 'node', args: ['x.cjs'], repro: 'r' };

test('the features are read in the order of their names, whatever the disk says', (t) => {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-edges-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const names = ['a', 'a-b', 'b', 'c2', 'd'];
	names.forEach((feature, at) => {
		const folder = path.join(root, rel('tools.test'), 'features', feature);
		fs.mkdirSync(folder, { recursive: true });
		const check = {
			...CHECK,
			id: feature,
			ordinal: at + 1,
			name: feature,
			args: [`${feature}.cjs`]
		};
		fs.writeFileSync(
			path.join(folder, 'suite.json'),
			JSON.stringify({ schema_version: 1, feature, checks: [check] })
		);
	});
	const { features, digest } = loadInventory(root);
	const { readdirSync } = fs;
	fs.readdirSync = (folder, options) => {
		const found = readdirSync(folder, options);
		return [...found.slice(2), ...found.slice(0, 2)].reverse();
	};
	try {
		assert.deepEqual([features, loadInventory(root).features], [names, names]);
		assert.equal(loadInventory(root).digest, digest);
	} finally {
		fs.readdirSync = readdirSync;
	}
});

test('checks are selected for a Mac', () => {
	const checks = [
		{ ...CHECK, id: 'a', platforms: ['darwin'] },
		{ ...CHECK, id: 'b', platforms: ['linux'] }
	];
	assert.deepEqual(
		selectChecks({ checks }, ['a', 'b'], 'darwin').map(({ id }) => id),
		['a']
	);
});

const CONTEXT = { platform: 'linux', source: 'a'.repeat(40), run_id: '7', run_attempt: '1' };
/** A whole lot whose checks last the times given; `also` changes its rows. */
function lot(times, footer, { jobs = 1, order } = {}) {
	const checks = times.map((_, at) => ({
		id: `c${at}`,
		feature: 'a',
		ordinal: at + 1,
		name: `n${at}`,
		repro: `r${at}`
	}));
	const rows = checks.flatMap((check, at) => {
		const row = {
			ordinal: at + 1,
			check_id: check.id,
			global_ordinal: check.ordinal,
			name: check.name
		};
		const result = {
			reproduce: check.repro,
			status: 'PASS',
			exit_code: 0,
			signal: null,
			error_code: null,
			duration_ms: times[at]
		};
		return [
			{ type: 'start', ...row },
			{ type: 'result', ...row, ...result }
		];
	});
	const inventory = { digest: 'd'.repeat(64), features: ['a'], checks };
	const header = {
		type: 'suite',
		schema_version: 1,
		suite: 'js',
		mode: 'feature',
		feature: 'a',
		inventory_sha256: inventory.digest,
		planned_count: checks.length,
		jobs,
		platform: 'linux',
		ci_source_sha: CONTEXT.source,
		ci_run_id: '7',
		ci_run_attempt: '1'
	};
	const end = {
		type: 'complete',
		executed_count: checks.length,
		passed: checks.length,
		failed: 0,
		...footer
	};
	const between = order ? order.map((at) => rows[at]) : rows;
	return () => validateFeatureJournals(inventory, [[header, ...between, end]], CONTEXT).checks;
}

test('a check may last no time, and a run less than a thousandth of it is no contradiction', () => {
	assert.equal(lot([0], { child_duration_ms: 0, duration_ms: 0 })(), 1);
	assert.equal(lot([0.5], { child_duration_ms: 0.5, duration_ms: 0.5 })(), 1);
	assert.equal(lot([0], { child_duration_ms: 0.001, duration_ms: 0 })(), 1);
	assert.throws(
		lot([0], { child_duration_ms: 0.0011, duration_ms: 1 }),
		/child duration total disagrees/
	);
});

test('a check that ended frees one worker, and no more', () => {
	const times = { child_duration_ms: 3, duration_ms: 3 };
	assert.equal(lot([1, 1, 1], times)(), 3);
	// The first ends, then two start while the run has one worker.
	assert.throws(lot([1, 1, 1], times, { order: [0, 1, 2, 4, 3, 5] }), /repeated or unfinished/);
});
