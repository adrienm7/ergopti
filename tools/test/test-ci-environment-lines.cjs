// tools/test/test-ci-environment-lines.cjs

/**
 * ==============================================================================
 * MODULE: CI Environment and Site Matrix Tests
 * DESCRIPTION:
 * Workflow steps read their folders and product names from the lines
 * paths-env.cjs appends to the job environment, and the site jobs their matrix
 * from site-matrix.cjs. These read both as a workflow does.
 *
 * ROOT CAUSE ENCODED:
 * A renamed or missing variable only shows in the workflow that reads it, and
 * neither script had a test of its own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { environmentLines } = require('../ci/runner/paths-env.cjs');
const { planSiteLots } = require('../ci/scope/site-matrix.cjs');
const products = require('../lib/product/products.cjs');
const { ids } = require('../lib/repo-paths.cjs');

const script = (name) => path.join(__dirname, '..', 'ci', name);

function environment() {
	const naming = {
		reverse_dns: { current: 'a.b', target: 'c.d' },
		products: { 'the-app': { current: { file_stem: 'Name' }, target: { file_stem: 'Next' } } }
	};
	assert.equal(
		environmentLines({ 'one.two-three': 'x/y', z9: 'w' }, naming),
		'P_ONE_TWO_THREE=x/y\nP_Z9=w\nPRODUCT_REVERSE_DNS=a.b\nPRODUCT_THE_APP_FILE_STEM=Name\n'
	);
	const done = spawnSync(process.execPath, [script('runner/paths-env.cjs')], { encoding: 'utf8' });
	assert.equal(done.status, 0, done.stderr);
	assert.equal(done.stdout, environmentLines(ids, products.manifest));
	assert.ok(done.stdout.includes(`\nPRODUCT_APP_DISPLAY=${products.name('app', 'display')}\n`));
	const imported = spawnSync(
		process.execPath,
		['-e', `require(${JSON.stringify(script('runner/paths-env.cjs'))})`],
		{ encoding: 'utf8' }
	);
	assert.equal(imported.stdout, '');
}

const LOTS = {
	'Stable site': { target: 'main', base_path: '' },
	'Development site': { target: 'dev', base_path: '/dev' }
};

function matrix() {
	const lot = Object.keys(LOTS);
	const planned = planSiteLots('plan', {});
	assert.deepEqual(planned.matrix, { lot });
	assert.deepEqual(planned.metadata, LOTS);
	assert.deepEqual(planned.a11yMatrix.lot, lot);
	assert.ok(planned.a11yMatrix.shard.length > 0);
	const cell = {
		SITE_LOT: 'Development site',
		SITE_METADATA: JSON.stringify(LOTS),
		ERGOPTI_SITE_TARGET: 'dev',
		BASE_PATH: '/dev'
	};
	assert.deepEqual(planSiteLots('admit', cell), planned);
	const differs = /Selected site lot differs from the actual build target and base/;
	assert.throws(() => planSiteLots('admit', { ...cell, ERGOPTI_SITE_TARGET: 'main' }), differs);
	assert.throws(() => planSiteLots('admit', { ...cell, BASE_PATH: '' }), differs);
	assert.throws(() => planSiteLots('other', cell), /Unknown site matrix operation/);
}

/** The step writes the three outputs the next jobs read. */
function matrixCommand() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'site-matrix-'));
	const output = path.join(folder, 'output');
	const run = (args, port = output) =>
		spawnSync(process.execPath, [script('scope/site-matrix.cjs'), ...args], {
			encoding: 'utf8',
			env: { ...process.env, GITHUB_OUTPUT: port }
		});
	try {
		const done = run(['plan']);
		assert.deepEqual([done.status, done.stdout, done.stderr], [0, '', '']);
		const planned = planSiteLots('plan', {});
		assert.equal(
			fs.readFileSync(output, 'utf8'),
			`matrix=${JSON.stringify(planned.matrix)}\nmetadata=${JSON.stringify(planned.metadata)}\n` +
				`a11y_matrix=${JSON.stringify(planned.a11yMatrix)}\n`
		);
		for (const [args, port] of [
			[[], output],
			[['plan', 'more'], output],
			[['plan'], '']
		]) {
			const refused = run(args, port);
			assert.equal(refused.status, 1, args.join(' '));
			assert.match(refused.stderr, /Usage: node .*site-matrix\.cjs plan\|admit with GITHUB_OUTPUT/);
		}
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

environment();
matrix();
matrixCommand();
console.log('CI environment lines and site matrix: passed.');
