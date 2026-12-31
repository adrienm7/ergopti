// tools/test/mutation/tools/maintainer-moves/lib/repo.js

/**
 * ==============================================================================
 * MODULE: Throwaway Repository For The Maintainer Movers
 * DESCRIPTION:
 * Builds a small Git repository in a temporary folder, with copies of the mover
 * scripts of the tree the test sits in, so a command runs as a user runs it and
 * never touches the real checkout. The copies are left out of Git, so the
 * movers do not see themselves.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

import isolated from '../../../../lib/isolated-git-env.cjs';
import repoPaths from '../../../../../lib/repo-paths.cjs';

const REPO = repoPaths.REPO_ROOT;
const TOOLS = repoPaths.rel('tools');
const MAINTAINER = repoPaths.rel('tools.maintainer');
const SCRIPTS = [
	...['move-folder', 'move-to-package', 'split-folder', 'rename-product'].map(
		(name) => `${MAINTAINER}/${name}.cjs`
	),
	repoPaths.rel('tools.ci', 'publishing/pack-package.cjs'),
	`${TOOLS}/audit/structure/derive.cjs`
];
/** The list of the pins computed from several files: none, unless a test plants its own. */
const DERIVED_PINS = `${TOOLS}/audit/structure/edits.cjs`;
/** What the movers and their libraries require; none of them has a dependency. */
const PACKAGES = ['prettier', 'smol-toml', 'yaml'];
const FOLDERS = [repoPaths.rel('tools.lib'), repoPaths.rel('tools.test', 'lib')];
/** The real folders the copied movers look up, under their own ids. */
const SHARED_IDS = [
	'tools',
	'tools.build',
	'tools.codegen',
	'tools.lib',
	'tools.lint',
	'tools.test',
	'tools.maintainer',
	'github',
	'docs.plans',
	'docs.tooling'
];

/** The roots and anchors every copied library asks for. */
const manifestOf = (extra = {}) => ({
	schema: 1,
	roots: {
		...Object.fromEntries(SHARED_IDS.map((id) => [id, repoPaths.rel(id)])),
		app: 'old/app',
		...extra.roots
	},
	anchors: { 'app.shared': '{app}/shared', ...extra.anchors },
	mounts: [],
	remote_contracts: {},
	literal_holders: [],
	history: [],
	former: {},
	...extra.rest
});

/** Text of a JSON file as the repository writes it. */
const json = (value) => `${JSON.stringify(value, null, '\t')}\n`;

/**
 * Writes files below a folder, making their folders.
 * @param {string} root
 * @param {Record<string, string|Buffer>} files By relative path.
 */
function put(root, files) {
	for (const [file, content] of Object.entries(files)) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), content);
	}
}

/**
 * Gives the repository its own copy of the packages the movers load. Never a
 * link into the real ones: a mutated npm command installs for real, and npm
 * deletes through a link to a folder of packages.
 * @param {string} root
 */
function copyPackages(root) {
	for (const name of PACKAGES)
		fs.cpSync(path.join(REPO, 'node_modules', name), path.join(root, 'node_modules', name), {
			recursive: true,
			dereference: true
		});
}

/** The environment of the tests without what tells npm about another project. */
const withoutNpm = (env) =>
	Object.fromEntries(Object.entries(env).filter(([name]) => !/^npm_/i.test(name)));

/**
 * Makes a committed repository holding `files`, removed with the test.
 * @param {import('node:test').TestContext} t
 * @param {{files?: object, manifest?: object, untracked?: object}} [options]
 *   `untracked` adds files Git is told to leave alone, such as fake generators.
 * @returns {object} The repository and what reads and runs it.
 */
function repository(t, { files = {}, manifest = manifestOf(), untracked = {} } = {}) {
	const base = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'movers-')));
	t.after(() => fs.rmSync(base, { recursive: true, force: true }));
	const root = path.join(base, 'repo');
	for (const file of SCRIPTS) put(root, { [file]: fs.readFileSync(path.join(REPO, file)) });
	for (const folder of FOLDERS)
		fs.cpSync(path.join(REPO, folder), path.join(root, folder), { recursive: true });
	put(root, { [DERIVED_PINS]: 'exports.DERIVED_PINS = [];\n' });
	copyPackages(root);
	// File by file: Git refuses to add a tracked file below an ignored folder.
	const copies = fs
		.readdirSync(path.join(root, TOOLS), { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) => path.relative(root, path.join(entry.parentPath, entry.name)));
	put(root, { 'manifest/paths.json': json(manifest), ...files, ...untracked });
	const env = {
		...withoutNpm(isolated.isolatedGitEnv()),
		npm_config_update_notifier: 'false',
		HOME: base,
		USERPROFILE: base,
		GIT_CONFIG_GLOBAL: path.join(base, 'gitconfig'),
		GIT_CONFIG_NOSYSTEM: '1',
		GIT_AUTHOR_NAME: 'T',
		GIT_AUTHOR_EMAIL: 't@example.test',
		GIT_COMMITTER_NAME: 'T',
		GIT_COMMITTER_EMAIL: 't@example.test'
	};
	const git = (...args) => {
		const done = spawnSync('git', args, { cwd: root, env, encoding: 'utf8' });
		if (done.status !== 0) throw new Error(`git ${args.join(' ')}: ${done.stderr}`);
		return done.stdout;
	};
	git('init', '-q');
	const left = [...copies, ...Object.keys(untracked), 'node_modules']
		.filter((file) => !Object.hasOwn(files, file))
		.map((file) => `/${file.replaceAll('\\', '/')}`);
	put(root, { '.git/info/exclude': `${left.join('\n')}\n` });
	git('add', '-f', '--', ...Object.keys(files), 'manifest/paths.json');
	git('commit', '-qm', 'base');
	return {
		root,
		base,
		env,
		git,
		// A further script of the tree under test, left out of Git like the others.
		copy: (file) => {
			put(root, { [file]: fs.readFileSync(path.join(REPO, file)) });
			fs.appendFileSync(path.join(root, '.git/info/exclude'), `/${file}\n`);
		},
		put: (more) => put(root, more),
		read: (file) => fs.readFileSync(path.join(root, file), 'utf8'),
		json: (file) => JSON.parse(fs.readFileSync(path.join(root, file), 'utf8')),
		has: (file) => fs.existsSync(path.join(root, file)),
		status: () => git('status', '--porcelain').split('\n').filter(Boolean).sort(),
		run: (script, args, extra = {}) =>
			spawnSync(process.execPath, [path.join(root, MAINTAINER, script), ...args], {
				cwd: root,
				env: { ...env, ...extra },
				encoding: 'utf8'
			}),
		snapshot: () => snapshot(root)
	};
}

/**
 * Every file outside Git and the packages, with its content.
 * @param {string} root
 * @returns {Record<string, string>}
 */
function snapshot(root) {
	const found = {};
	const walk = (rel) => {
		for (const entry of fs.readdirSync(path.join(root, rel), { withFileTypes: true })) {
			const file = rel ? `${rel}/${entry.name}` : entry.name;
			if (['.git', 'node_modules', 'tools'].includes(file)) continue;
			if (entry.isDirectory()) walk(file);
			else found[file] = fs.readFileSync(path.join(root, file), 'utf8');
		}
	};
	walk('');
	return found;
}

/**
 * Runs a command that must be refused and proves that nothing changed.
 * @param {object} repo A repository of this module.
 * @param {string} script The mover.
 * @param {string[]} args Its arguments.
 * @param {RegExp|string} message What stderr says.
 */
function assertRefused(repo, script, args, message) {
	const before = repo.snapshot();
	const status = repo.status();
	const run = repo.run(script, args);
	assert.equal(run.status, 1, run.stdout);
	if (typeof message === 'string') assert.equal(run.stderr, message);
	else assert.match(run.stderr, message);
	assert.deepEqual(repo.snapshot(), before);
	assert.deepEqual(repo.status(), status);
}

export { DERIVED_PINS, assertRefused, json, manifestOf, put, repository };
