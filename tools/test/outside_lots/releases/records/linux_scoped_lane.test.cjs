// tools/test/outside_lots/releases/records/linux_scoped_lane.test.cjs

/**
 * ==============================================================================
 * MODULE: Narrowed Linux Lane Test
 * DESCRIPTION:
 * A push that touches little runs a part of the Linux lane. What it leaves out is
 * named by the plan kept with the run, and by nothing else: a row left out without
 * it, run although it was left out, or counted twice, is refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const products = require('../../../../lib/product/products.cjs');
const repoPaths = require('../../../../lib/repo-paths.cjs');
const { create } = require('../../../../ci/release/publication-plan.cjs');
const { loadPlan, lotsOfRun } = require('../../../../ci/scope/linux-install-matrix.cjs');
const UnitScope = require('../../../../ci/scope/unit-scope.cjs');
const { verifyAggregate } = require('../../../linux-ci-evidence.cjs');
const { SHA, changed } = require('../../support/evidence_records.cjs');

const [RUN, LEFT] = UnitScope.everyRow('linux');
const install = loadPlan(repoPaths.REPO_ROOT);
const idOf = (lot) => install.metadata[lot].id;
const kept = lotsOfRun(install, false);
const later = install.matrix.lot.find((lot) => !kept.includes(lot));

/** The plan of a push to dev that runs these Unit rows. */
const plan = (rows) =>
	create({
		GITHUB_REPOSITORY: 'adrienm7/ergopti',
		GITHUB_SHA: SHA,
		GITHUB_RUN_ID: '9',
		GITHUB_RUN_ATTEMPT: '1',
		GITHUB_EVENT_NAME: 'push',
		GITHUB_REF: 'refs/heads/dev',
		CI_OS_SELECTION: 'all',
		CI_PLAN_RELEASE: 'false',
		CI_PLAN_CHANNEL: 'dev',
		CI_PLAN_LINUX_BUNDLE: `${products.name('app', 'asset_stem')}-linux.tar.gz`,
		CI_PLAN_LANE_WINDOWS: 'false',
		CI_PLAN_LANE_MACOS: 'false',
		CI_PLAN_LANE_LINUX: 'true',
		CI_PLAN_UNIT_ROWS_WINDOWS: 'full',
		CI_PLAN_UNIT_ROWS_MACOS: 'full',
		CI_PLAN_UNIT_ROWS_LINUX: rows,
		CI_PLAN_TAIL_WINDOWS: 'false',
		CI_PLAN_TAIL_MACOS: 'false',
		CI_PLAN_TAIL_LINUX: 'true',
		CI_PLAN_COMMON_CHECKS: 'full',
		CI_PLAN_CARRIED_REDS: '',
		CI_PLAN_COMMON_SITE: 'true'
	});

const record = (job, subjects, more = {}) => ({
	schema_version: 1,
	job,
	sha: SHA,
	architecture: 'amd64',
	distro: 'ubuntu',
	session: 'none',
	interpreter: 'LuaJIT 2.1',
	subjects,
	...more
});

/** A narrowed run: one Unit row of two, the installs of a push, the rest for later. */
const run = () => ({
	manifest: {
		schema_version: 1,
		jobs: {
			'test-linux': {
				classification: 'mandatory',
				shards: [RUN, LEFT],
				subjects: { run: 1, left: 1 },
				shard_subjects: { [RUN]: ['run'], [LEFT]: ['left'] }
			},
			'install-linux': {
				classification: 'mandatory',
				subjects: { [idOf(kept[0])]: 1, [idOf(later)]: 1 }
			},
			whole: { classification: 'complete', subjects: { all: 1 } }
		}
	},
	needs: {
		'test-linux': { result: 'success' },
		'install-linux': { result: 'success' },
		whole: { result: 'skipped' }
	},
	evidence: [
		record('test-linux', { run: 5 }, { shard: RUN }),
		record('test-linux', {}, { shard: LEFT, scoped_out: true }),
		record('install-linux', { [idOf(kept[0])]: 1 })
	],
	expectedSha: SHA,
	plan: plan(`scoped:${RUN}`)
});

test('what the plan leaves out is admitted, by its name', () => {
	assert.notEqual(LEFT, undefined);
	assert.deepEqual(verifyAggregate(run()), { scoped_out: [LEFT] });
	const whole = changed(run(), 'evidence.1', record('test-linux', { left: 1 }, { shard: LEFT }));
	assert.deepEqual(verifyAggregate(whole), { scoped_out: [LEFT] }, 'a row may still run');
});

test('what the plan does not leave out is refused', () => {
	const out = (shard) =>
		`test-linux shard ${shard} is scoped out without the persisted plan leaving it out`;
	for (const [field, value, message] of [
		['plan', null, out(LEFT)],
		['plan', plan(`scoped:${RUN},${LEFT}`), out(LEFT)],
		['evidence.1.scoped_out', 'yes', out(LEFT)],
		['evidence.1.scoped_out', false, out(LEFT)],
		['evidence.1.subjects', { left: 1 }, out(LEFT)],
		['evidence.0', record('test-linux', {}, { shard: RUN, scoped_out: true }), out(RUN)],
		[
			'evidence.2',
			record('install-linux', {}, { scoped_out: true }),
			'install-linux shard undefined is scoped out without the persisted plan leaving it out'
		],
		[
			'evidence.2',
			record('other', {}, { scoped_out: true }),
			'other shard undefined is scoped out without the persisted plan leaving it out'
		],
		['needs.whole.result', 'success', 'whole is left to the complete run and concluded success'],
		['needs.whole.result', 'failure', 'whole is left to the complete run and concluded failure'],
		[
			'evidence.2.subjects',
			{ [idOf(kept[0])]: 1, [idOf(later)]: 1 },
			`install-linux/${idOf(later)} is left to the complete run and was recorded`
		],
		[
			'evidence.2.subjects',
			{ [idOf(later)]: 1 },
			`successful job install-linux has no evidence for ${idOf(kept[0])}`
		]
	])
		assert.throws(() => verifyAggregate(changed(run(), field, value)), { message }, message);
	const foreign = run();
	foreign.plan.context.source_sha = 'f'.repeat(40);
	assert.throws(() => verifyAggregate(foreign), {
		message: 'the persisted plan belongs to another source'
	});
	const odd = run();
	odd.plan.plan.lane_linux = 'perhaps';
	assert.throws(() => verifyAggregate(odd), 'a plan the run never wrote is not read');
	const missing = run();
	delete missing.needs.whole;
	assert.throws(() => verifyAggregate(missing), {
		message: 'mandatory job whole is missing from needs'
	});
});

test('a complete run leaves nothing for later', () => {
	const complete = run();
	complete.plan = null;
	complete.evidence[1] = record('test-linux', { left: 1 }, { shard: LEFT });
	complete.evidence[2].subjects[idOf(later)] = 1;
	complete.evidence.push(record('whole', { all: 1 }));
	complete.needs.whole.result = 'success';
	assert.deepEqual(verifyAggregate(complete), { scoped_out: [] });
	for (const [field, value, message] of [
		['needs.whole.result', 'skipped', 'mandatory job whole concluded skipped'],
		[
			'evidence.2.subjects',
			{ [idOf(kept[0])]: 1 },
			`successful job install-linux has no evidence for ${idOf(later)}`
		]
	])
		assert.throws(() => verifyAggregate(changed(complete, field, value)), { message });
});

test('the command reads the kept plan, and says which rows it left out', () => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-scoped-lane-'));
	try {
		const at = (...names) => path.join(folder, ...names);
		const { manifest, needs, evidence, plan: record } = run();
		fs.mkdirSync(at('records'));
		fs.writeFileSync(at('manifest.json'), JSON.stringify(manifest));
		fs.writeFileSync(at('plan.json'), `${JSON.stringify(record)}\n`, { mode: 0o600 });
		evidence.forEach((one, index) =>
			fs.writeFileSync(at('records', `${index}.json`), JSON.stringify(one))
		);
		const answer = spawnSync(
			process.execPath,
			[
				repoPaths.abs('tools.test', 'linux-ci-evidence.cjs'),
				'verify',
				...['--manifest', at('manifest.json'), '--needs', JSON.stringify(needs)],
				...['--evidence-dir', at('records'), '--sha', SHA, '--plan', at('plan.json')]
			],
			{ encoding: 'utf8' }
		);
		assert.deepEqual(
			[answer.status, answer.stdout, answer.stderr],
			[0, `Unit rows left out by the persisted change impact plan: ${LEFT}\n`, '']
		);
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
});
