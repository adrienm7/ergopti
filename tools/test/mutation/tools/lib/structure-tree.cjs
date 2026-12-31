// tools/test/mutation/tools/lib/structure-tree.cjs

/**
 * ==============================================================================
 * MODULE: Planted Trees For The Structure Tools
 * DESCRIPTION:
 * Small Git repositories the structure tools work on in their tests: the live
 * tree moves, a planted one says exactly what a test means. `plantTools` also
 * copies the tools into the repository, since they work on the checkout they
 * stand in.
 * ==============================================================================
 */

'use strict';

const { execFileSync, spawnSync } = require('node:child_process');
const crypto = require('node:crypto');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { isolatedGitEnv } = require('../../../lib/isolated-git-env.cjs');
const { REPO_ROOT, rel } = require('../../../../lib/repo-paths.cjs');

// What the structure tools read of the repository, besides the tree they plan.
const STRUCTURE = rel('tools', 'audit', 'structure');
const TOOLS = [
	STRUCTURE,
	rel('tools.lib', 'paths.cjs'),
	rel('tools.lib', 'repo-paths.cjs'),
	rel('tools.lib', 'path_pattern.cjs'),
	rel('tools.lib', 'source-identities.cjs'),
	rel('tools.lib', 'drivers', 'script-source.cjs'),
	rel('tools.lib', 'text', 'text-escape.cjs'),
	rel('tools.test', 'lib', 'isolated-git-env.cjs'),
	'manifest/paths.json',
	rel('docs', 'design', 'structure-plan', '2026-11')
];
const IDENTITY = ['-c', 'user.name=t', '-c', 'user.email=t@t', '-c', 'core.autocrlf=false'];

const sha256 = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** The handle of a repository at `root`: its files, its Git and its commits. */
function handle(root) {
	const env = isolatedGitEnv();
	const git = (...args) =>
		execFileSync('git', [...IDENTITY, ...args], { cwd: root, env, encoding: 'utf8' });
	const at = (file) => path.join(root, file);
	const write = (file, content) => {
		fs.mkdirSync(path.dirname(at(file)), { recursive: true });
		fs.writeFileSync(at(file), content);
	};
	const move = (from, to, content) => {
		fs.mkdirSync(path.dirname(at(to)), { recursive: true });
		git('mv', from, to);
		if (content !== undefined) write(to, content);
	};
	const commit = (message = 'base') => {
		git('add', '-A');
		git('commit', '-q', '-m', message);
	};
	const read = (file) => fs.readFileSync(at(file), 'utf8');
	return { root, git, at, write, move, commit, read, has: (file) => fs.existsSync(at(file)) };
}

/**
 * Plants a committed repository, removed when the test ends.
 * @param {import('node:test').TestContext} context The running test.
 * @param {Record<string, string|Buffer>} files Its files, by repository path.
 * @param {string[]} [copied] Files and folders of this checkout it also holds.
 */
function plant(context, files, copied = []) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-structure-')));
	context.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const repo = handle(root);
	for (const file of copied)
		fs.cpSync(path.join(REPO_ROOT, file), repo.at(file), { recursive: true });
	repo.git('init', '-q');
	for (const [file, content] of Object.entries(files)) repo.write(file, content);
	repo.commit();
	return repo;
}

/**
 * Plants a repository holding the structure tools; `run` starts one of them.
 * @returns {object} The handle of `plant`, with `run(script, args, env)`.
 */
function plantTools(context, files) {
	const repo = plant(context, files, TOOLS);
	const run = (script, args = [], env = {}) => {
		const result = spawnSync(process.execPath, [`${STRUCTURE}/${script}`, ...args], {
			cwd: repo.root,
			encoding: 'utf8',
			env: { ...isolatedGitEnv(), ...env }
		});
		if (result.error) throw result.error;
		return result;
	};
	return { ...repo, run };
}

module.exports = { STRUCTURE, plant, plantTools, sha256 };
