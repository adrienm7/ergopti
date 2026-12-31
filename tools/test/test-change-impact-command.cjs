// tools/test/test-change-impact-command.cjs

/**
 * ==============================================================================
 * MODULE: Change Impact Command Line Tests
 * DESCRIPTION:
 * CI runs the planner as a command: « plan » for a developer, « ci » for the
 * validate job. These run it on a planted checkout and read what it writes.
 *
 * ROOT CAUSE ENCODED:
 * The command line, its annotations, its summary and the selections it asks of
 * the pre-push rules had no test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const { preloadPatch } = require('./lib/preload-patch.cjs');
const planted = require('./fixtures/planted-checkout.cjs');

const { APP, SCRIPT, commit, git, plantCheckout, remove, root, write } = planted;

/** Two lots, one per stage, in place of the real JS suite. */
const INVENTORY = `{
	loadInventory: () => ({
		features: ['planted', 'integration-other'],
		checks: ['planted', 'integration-other'].map((id) => ({
			id,
			feature: id,
			name: id,
			args: ['a.cjs']
		}))
	})
}`;

const preload = path.join(root, '.git', 'preload.cjs');
const askedFile = path.join(root, '.git', 'asked');

/** A checkout in place of the real one, for a spawned command. */
function writePreload(at = root) {
	const real = (name) => JSON.stringify(require.resolve(name));
	const patched = preloadPatch([
		[require.resolve('../lib/repo-paths.cjs'), `{ REPO_ROOT: ${JSON.stringify(at)} }`],
		[require.resolve('./lib/js-feature-inventory.cjs'), INVENTORY]
	]);
	fs.writeFileSync(
		preload,
		`${patched}
// The pre-push selection, which reads the real tree, answers from here and says
// what it was asked.
const verify = ${real('./verify-change.cjs')};
const asked = (line) => require('node:fs').appendFileSync(${JSON.stringify(askedFile)}, line + '\\n');
require.cache[verify] = {
	id: verify,
	filename: verify,
	loaded: true,
	exports: {
		diffTextReader: (range) => (asked('diff ' + range), 'text of ' + range),
		changeCheckIds: (files, text) => (asked('checks ' + files + ' | ' + text), new Set()),
		driverTestScope: (files, text) => {
			asked('scope ' + files + ' | ' + text);
			const lanes = ['windows', 'macos', 'linux'];
			return {
				tests: new Map(lanes.map((lane) => [lane, new Set()])),
				unscoped: new Map(lanes.map((lane) => [lane, []]))
			};
		}
	}
};
const child = require('node:child_process');
const run = child.execFileSync;
child.execFileSync = (program, argv, options) =>
	program === 'gh' ? '{"workflow_runs":[]}' : run(program, argv, options);
`
	);
}

const cli = (argv, env = {}) =>
	spawnSync(process.execPath, ['--require', preload, SCRIPT, ...argv], {
		encoding: 'utf8',
		env: { ...isolatedGitEnv(), ...env }
	});

const LANES_ON = {
	CI_LANE_WINDOWS: 'true',
	CI_LANE_MACOS: 'true',
	CI_LANE_LINUX: 'true',
	GITHUB_REPOSITORY: 'owner/name',
	CI_RELEASE: 'false'
};

/** « plan » and the arguments it refuses. */
function planCommand(base) {
	write(`${APP}/linux/feature/init.lua`, '-- planned\n');
	commit('a linux change to plan');
	const planned = cli(['plan', base]);
	assert.equal(planned.status, 0, planned.stderr);
	assert.ok(planned.stdout.startsWith('{\n  "full": '));
	assert.ok(planned.stdout.endsWith('}\n'));
	assert.equal(JSON.parse(planned.stdout).files, undefined);
	assert.equal(JSON.parse(planned.stdout).lanes.linux, true);
	const stranger = 'f'.repeat(40);
	const lost = cli(['plan', stranger]);
	assert.deepEqual([lost.status, lost.stderr], [1, `HEAD does not descend from ${stranger}\n`]);
	const aside = git('commit-tree', 'HEAD^{tree}', '-m', 'aside');
	assert.equal(cli(['plan', aside]).stderr, `HEAD does not descend from ${aside}\n`);
	const usage = /^Usage: node \S*change-impact\.cjs ci \| plan <base>\n$/;
	for (const argv of [[], ['ci', 'more'], ['plan'], ['plan', base, 'more'], ['other']]) {
		const refused = cli(argv);
		assert.equal(refused.status, 1, argv.join(' '));
		assert.match(refused.stderr, usage);
	}
}

/** « ci » on a dev push that no run has proven yet. */
function pushRun() {
	const summary = path.join(root, '.git', 'summary');
	const push = { ...LANES_ON, CI_EVENT: 'push', CI_REF: 'refs/heads/dev' };
	const first = cli(['ci'], { ...push, GITHUB_STEP_SUMMARY: summary });
	assert.equal(first.status, 0, first.stderr);
	assert.match(first.stdout, /^lane_windows=true\n/);
	assert.match(first.stderr, /^::notice::Windows lane runs: /);
	assert.match(fs.readFileSync(summary, 'utf8'), /^## Change impact plan\n/);
	const quiet = cli(['ci'], { ...push, GITHUB_STEP_SUMMARY: '' });
	assert.equal(quiet.status, 0, quiet.stderr);
}

/** « ci » on a pull request. */
function pullRequestRun() {
	// A pull request: each selection reads the changes since its base.
	const before = git('rev-parse', 'HEAD');
	const changed = `${APP}/linux/feature/init.lua`;
	write(changed, '-- changed\n');
	commit('a linux change');
	const pull = {
		...LANES_ON,
		CI_EVENT: 'pull_request',
		CI_REF: 'refs/pull/1/merge',
		CI_PR_BASE: before
	};
	fs.rmSync(askedFile, { force: true });
	const narrowed = cli(['ci'], pull);
	assert.equal(narrowed.status, 0, narrowed.stderr);
	assert.match(narrowed.stdout, /\ncomplete=false\n/);
	const range = `${before}..HEAD`;
	const calls = new Set(fs.readFileSync(askedFile, 'utf8').split('\n').filter(Boolean));
	assert.deepEqual([...calls].sort(), [
		`checks ${changed} | text of ${range}`,
		`diff ${range}`,
		`scope ${changed} | text of ${range}`
	]);
}

/** « ci » on the manual run of a branch: its changes since it left its base. */
function branchRun() {
	const fork = git('rev-parse', 'HEAD');
	git('update-ref', 'refs/remotes/origin/batch', fork);
	const changed = `${APP}/linux/feature/init.lua`;
	write(changed, '-- changed on a branch\n');
	commit('a branch change');
	const env = {
		...LANES_ON,
		CI_EVENT: 'workflow_dispatch',
		CI_REF: 'refs/heads/work',
		CI_SCOPE: 'changed',
		CI_BASE_BRANCH: 'batch'
	};
	fs.rmSync(askedFile, { force: true });
	const narrowed = cli(['ci'], env);
	assert.equal(narrowed.status, 0, narrowed.stderr);
	assert.match(narrowed.stdout, /^lane_windows=false\nlane_macos=false\nlane_linux=true\n/);
	assert.ok(fs.readFileSync(askedFile, 'utf8').includes(`diff ${fork}..HEAD\n`));
	for (const name of ['--all', 'a..b', '', '-x', 'a b'])
		assert.equal(
			cli(['ci'], { ...env, CI_BASE_BRANCH: name }).stderr,
			`Invalid base branch: ${name}\n`
		);
	const unknown = cli(['ci'], { ...env, CI_BASE_BRANCH: 'gone' });
	assert.equal(unknown.status, 1);
	assert.equal(unknown.stdout, '');
}

/** « ci » on a branch that took its base in, and was taken in by it: from the closest place. */
function twiceForkedRun() {
	const start = git('rev-parse', 'HEAD');
	const side = (name, count) => {
		git('checkout', '-q', '--detach', start);
		for (let index = 0; index < count; index += 1)
			write(`${APP}/linux/${name}/part_${index}.lua`, `-- ${name} ${index}\n`);
		commit(name);
		return git('rev-parse', 'HEAD');
	};
	const join = (first, second) => {
		git('checkout', '-q', '--detach', first);
		git('merge', '-q', '--no-edit', second);
		return git('rev-parse', 'HEAD');
	};
	// Each side is the larger one in turn, as Git may print either base first.
	for (const [turn, sizes] of [
		['once', [6, 1]],
		['again', [1, 6]]
	]) {
		const sides = sizes.map((count, index) => side(`${turn}_${index}`, count));
		git('update-ref', 'refs/remotes/origin/batch', join(sides[0], sides[1]));
		join(sides[1], sides[0]);
		write(`${APP}/linux/feature/init.lua`, `-- ${turn}\n`);
		commit(turn);
		fs.rmSync(askedFile, { force: true });
		const run = cli(['ci'], {
			...LANES_ON,
			CI_EVENT: 'workflow_dispatch',
			CI_REF: 'refs/heads/work',
			CI_SCOPE: 'changed',
			CI_BASE_BRANCH: 'batch'
		});
		assert.equal(run.status, 0, run.stderr);
		const nearest = sides[sizes.indexOf(Math.max(...sizes))];
		assert.ok(fs.readFileSync(askedFile, 'utf8').includes(`diff ${nearest}..HEAD\n`), turn);
	}
}

/** « ci » in a clone without old file contents, as CI fetches: one download for all of them. */
function partialCloneRun() {
	const before = git('rev-parse', 'HEAD');
	const changed = [0, 1, 2, 3].map((index) => `${APP}/linux/feature/old_${index}.lua`);
	for (const file of changed) write(file, `-- ${file}, before\n`);
	commit('files to change');
	const base = git('rev-parse', 'HEAD');
	assert.notEqual(base, before);
	for (const file of changed) write(file, `-- ${file}, after\n`);
	commit('all of them changed');
	git('config', 'uploadpack.allowFilter', 'true');
	git('config', 'uploadpack.allowAnySHA1InWant', 'true');
	git('checkout', '-q', '-B', 'partial');
	const clone = path.join(root, '.git', 'partial');
	git('clone', '-q', '--filter=blob:none', '-b', 'partial', `file://${root}`, clone);
	const inClone = (...args) => git('-C', clone, ...args);
	const downloads = () =>
		fs.readdirSync(path.join(clone, '.git/objects/pack')).filter((name) => name.endsWith('.pack'))
			.length;
	const cloned = downloads();
	writePreload(clone);
	const run = cli(['ci'], {
		...LANES_ON,
		CI_EVENT: 'pull_request',
		CI_REF: 'refs/pull/1/merge',
		CI_PR_BASE: base
	});
	assert.equal(run.status, 0, run.stderr);
	for (const file of changed)
		assert.match(inClone('diff', '-U0', `${base}..HEAD`, '--', file), /, before\n/);
	assert.equal(downloads(), cloned + 1, 'the old files come in one request');
}

try {
	const base = plantCheckout();
	writePreload();
	planCommand(base);
	pushRun();
	pullRequestRun();
	branchRun();
	twiceForkedRun();
	partialCloneRun();
} finally {
	remove();
}
console.log('Change impact command line: passed.');
