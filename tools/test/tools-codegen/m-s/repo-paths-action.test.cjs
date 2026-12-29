// tools/test/tools-codegen/m-s/repo-paths-action.test.cjs

/**
 * ==============================================================================
 * MODULE: Repository Paths Action, Behavior
 * DESCRIPTION:
 * Runs the action that gives a job its paths the way the runner does, with an
 * environment file, and reads a workflow text through the same values.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const repoPaths = require('#paths');
const products = require('#products');
const { environmentLines, expandEnvironment } = require(
	repoPaths.abs('tools.ci', 'runner/paths-env.cjs')
);

const ACTION = repoPaths.abs('github', 'actions', 'repo-paths');
const declared = YAML.parse(fs.readFileSync(path.join(ACTION, 'action.yml'), 'utf8'));

/** Runs the action's entry from another folder, as a step after a checkout does. */
const act = (environment) =>
	spawnSync(process.execPath, [path.join(ACTION, declared.runs.main)], {
		cwd: os.tmpdir(),
		encoding: 'utf8',
		env: { ...process.env, GITHUB_ENV: '', ...environment }
	});

test('the action appends every path and product name to the environment file', (t) => {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'repo-paths-action-'));
	t.after(() => fs.rmSync(folder, { recursive: true, force: true }));
	const file = path.join(folder, 'env');
	fs.writeFileSync(file, 'KEPT=1\n');
	const run = act({ GITHUB_ENV: file });
	assert.equal(run.status, 0, run.stderr);
	const lines = environmentLines(repoPaths.ids, products.manifest);
	assert.equal(fs.readFileSync(file, 'utf8'), `KEPT=1\n${lines}`);
});

test('the action runs on the runner without a shell, and stops outside a job', () => {
	assert.match(declared.runs.using, /^node\d+$/);
	const run = act({});
	assert.notEqual(run.status, 0);
	assert.match(run.stderr, /GITHUB_ENV is not set/);
});

test('a workflow text is read with the paths its steps get', () => {
	const text = 'run: node ${{ env.P_TOOLS_TEST }}/x.cjs ${{ env.OTHER }} "$P_TOOLS"';
	assert.equal(
		expandEnvironment(text),
		`run: node ${repoPaths.rel('tools.test')}/x.cjs \${{ env.OTHER }} "$P_TOOLS"`
	);
	assert.throws(() => expandEnvironment('${{ env.P_GONE }}'), /P_GONE names no path id/);
});
