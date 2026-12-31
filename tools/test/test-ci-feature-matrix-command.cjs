// tools/test/test-ci-feature-matrix-command.cjs

/**
 * ==============================================================================
 * MODULE: Common Feature Matrix Command Tests
 * DESCRIPTION:
 * Runs the command that writes the Common plan and tells each lot job what it
 * runs, and reads the outputs the workflow receives.
 *
 * ROOT CAUSE ENCODED:
 * Only the plan functions had quick tests, so a lot job that received a wrong
 * suite or check list was only seen in a workflow.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { assertSilentImport } = require('./lib/silent-import.cjs');
const Matrix = require('../ci/scope/js-feature-matrix.cjs');
const CommonScope = require('../ci/scope/common-scope.cjs');
const { loadInventory } = require('./lib/js-feature-inventory.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');

const SCRIPT = require.resolve('../ci/scope/js-feature-matrix.cjs');
const SOURCE = 'a'.repeat(40);
const REF = 'refs/heads/dev';

function aPlanNeedsItsExactSource() {
	const inventory = { features: ['menus', 'integration-one'], digest: 'b'.repeat(64) };
	const plan = Matrix.createPlan(inventory, { source: SOURCE, ref: REF });
	assert.equal(plan.schema_version, 1);
	assert.deepEqual(plan.integration_matrix.lot, ['One'], 'one integration lot is enough');
	const refused = /^Error: Common plan requires exact source and inventory digests$/;
	for (const context of [null, { ref: REF }, { source: 'dev', ref: REF }])
		assert.throws(() => Matrix.createPlan(inventory, context), refused);
	for (const digest of [undefined, 'b', SOURCE])
		assert.throws(
			() => Matrix.createPlan({ ...inventory, digest }, { source: SOURCE, ref: REF }),
			refused,
			String(digest)
		);
}

function theCommandWritesWhatALotRuns() {
	const inventory = loadInventory(REPO_ROOT);
	const plan = Matrix.createPlan(inventory, { source: SOURCE, ref: REF });
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'matrix-'));
	try {
		const output = path.join(work, 'output');
		const run = (args, env = {}) => {
			fs.writeFileSync(output, '');
			const done = spawnSync(process.execPath, [SCRIPT, ...args], {
				encoding: 'utf8',
				env: {
					...process.env,
					GITHUB_SHA: SOURCE,
					GITHUB_REF: REF,
					GITHUB_OUTPUT: output,
					...env
				}
			});
			return { ...done, written: fs.readFileSync(output, 'utf8') };
		};
		const planned = run(['plan']);
		assert.equal(planned.status, 0, planned.stderr);
		assert.equal(planned.written, `plan=${JSON.stringify(plan)}\n`);
		const [lot, row] = Object.entries(plan.metadata).find(([, each]) => each.feature === 'menus');
		const features = Object.values(plan.metadata).map(({ feature }) => feature);
		const own = inventory.checks.filter((check) => check.feature === 'menus').slice(0, 2);
		const scoped = (checks) => ({
			mode: 'scoped',
			lots: Object.fromEntries(features.map((each) => [each, each === 'menus' ? checks : []]))
		});
		const select = (scope) =>
			run(['select', 'unit'], {
				COMMON_LOT: lot,
				COMMON_PLAN: JSON.stringify(plan),
				COMMON_SCOPE: JSON.stringify(scope)
			});
		const two = select(scoped(own.map(({ id }) => id)));
		assert.equal(two.status, 0, two.stderr);
		assert.equal(
			two.written,
			`suite=${row.suite}\nfeature=menus\nchecks=${own[0].id},${own[1].id}\n`
		);
		assert.equal(select(scoped([])).written, 'suite=left-out\nfeature=menus\nchecks=\n');
		assert.equal(
			select(CommonScope.fullScope()).written,
			`suite=${row.suite}\nfeature=menus\nchecks=\n`
		);
		// A lot that was given no scope must not take itself for one with nothing to run.
		const unscoped = run(['select', 'unit'], {
			COMMON_LOT: lot,
			COMMON_PLAN: JSON.stringify(plan),
			COMMON_SCOPE: undefined
		});
		assert.deepEqual([unscoped.status, unscoped.written], [1, ''], unscoped.stderr);
		for (const args of [[], ['plan', 'unit'], ['select'], ['select', 'other'], ['run', 'unit']]) {
			const usage = run(args);
			assert.equal(usage.status, 1, args.join(' '));
			assert.match(usage.stderr, /Usage: node .* plan\|select unit\|integration/);
			assert.equal(usage.written, '');
		}
		const silent = run(['plan'], { GITHUB_OUTPUT: '' });
		assert.equal(silent.status, 1);
		assert.match(silent.stderr, /GITHUB_OUTPUT is required/);
		assertSilentImport(SCRIPT);
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

aPlanNeedsItsExactSource();
theCommandWritesWhatALotRuns();
console.log('PASS Common feature matrix command: the plan and each lot job receive exact outputs');
