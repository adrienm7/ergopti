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
const pipeline = require(repoPaths.abs('tools.test', 'ci-pipeline.cjs'));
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

/** Opens a checkout of one entry and one box, whose job runs the given steps. */
function pipelineOf(t, steps, actions) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'repo-paths-pipeline-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const workflows = repoPaths.rel('github.workflows');
	const files = {
		[`${workflows}/ci.yml`]: `jobs:\n  box:\n    uses: ./${workflows}/ci-box.yml\n`,
		[`${workflows}/ci-box.yml`]: `jobs:\n  test:\n    runs-on: x\n    steps:\n${steps.map((step) => `      - ${step}\n`).join('')}`
	};
	for (const [name, text] of Object.entries(actions))
		files[repoPaths.rel('github', `actions/${name}/action.yml`)] = text;
	for (const [relative, text] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, relative)), { recursive: true });
		fs.writeFileSync(path.join(root, relative), text);
	}
	return pipeline.open(root);
}

const calls = (name) => `uses: ./${repoPaths.rel('github', `actions/${name}`)}`;
const SCRIPT_ACTION = "runs:\n  using: 'node24'\n  main: index.cjs\n";

test('the pipeline loader reads the paths of a step and of the action it runs', (t) => {
	const opened = pipelineOf(
		t,
		[calls('paths'), 'run: node ${{ env.P_TOOLS_TEST }}/a.cjs', calls('build')],
		{
			paths: SCRIPT_ACTION,
			build: `runs:\n  using: composite\n  steps:\n    - ${calls('paths')}\n    - run: node \${{ env.P_TOOLS }}/b.cjs\n`
		}
	);
	const body = opened.job('test');
	assert.ok(body.includes(`node ${repoPaths.rel('tools.test')}/a.cjs`));
	assert.ok(body.includes(`node ${repoPaths.rel('tools')}/b.cjs`));
	assert.equal(pipeline.steps(body).length, 5);
});

test('the pipeline loader still refuses an action whose steps it cannot show', (t) => {
	const nested = `runs:\n  using: composite\n  steps:\n    - ${calls('inner')}\n`;
	assert.throws(
		() => pipelineOf(t, [calls('a')], { a: 'runs:\n  using: docker\n' }).files(),
		/is not a composite action/
	);
	assert.throws(
		() => pipelineOf(t, [calls('a')], { a: nested, inner: nested }).files(),
		/inlines one level only/
	);
});
