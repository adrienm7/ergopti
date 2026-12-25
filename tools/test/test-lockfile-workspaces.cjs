// tools/test/test-lockfile-workspaces.cjs

/**
 * ==============================================================================
 * MODULE: Lockfile Workspaces Gate
 * DESCRIPTION:
 * Every npm workspace the root package.json declares has its entry in
 * package-lock.json, and the lock names no workspace that is gone. A Git merge
 * resolves package-lock.json line by line, so two branches that each add a
 * workspace can leave a lock `npm ci` refuses on every CI job; this gate fails
 * on the push instead.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');

/**
 * Turns one workspaces glob into a regular expression over POSIX folder paths.
 * @param {string} glob A workspaces pattern such as `<root>/**` or `<root>/*`.
 * @returns {RegExp} The matcher.
 */
function globToRegExp(glob) {
	const body = glob
		.split('/')
		.map((part) =>
			part === '**' ? '.*' : part.replace(/[.+^${}()|[\]\\]/g, '\\$&').replace(/\*/g, '[^/]*')
		)
		.join('/');
	return new RegExp(`^${body.replace(/\/\.\*$/, '(/.*)?')}$`);
}

/**
 * Lists the workspace folders the patterns select among the given folders.
 * @param {string[]} patterns The root package.json workspaces, negations included.
 * @param {string[]} folders Folders that hold a package.json, as POSIX paths.
 * @returns {string[]} The selected folders, sorted.
 */
function workspaceFolders(patterns, folders) {
	const include = patterns.filter((p) => !p.startsWith('!')).map(globToRegExp);
	const exclude = patterns.filter((p) => p.startsWith('!')).map((p) => globToRegExp(p.slice(1)));
	return folders
		.filter((dir) => include.some((re) => re.test(dir)) && !exclude.some((re) => re.test(dir)))
		.sort();
}

/**
 * Compares the declared workspaces with the lock's workspace entries.
 * @param {string[]} declared The workspace folders package.json selects.
 * @param {object} lock The parsed package-lock.json.
 * @returns {string[]} One message per workspace missing from the lock or left in it.
 */
function lockProblems(declared, lock) {
	const packages = lock.packages || {};
	const locked = Object.entries(packages)
		.filter(([key, entry]) => key.startsWith('node_modules/') && entry.link === true)
		.map(([, entry]) => entry.resolved);
	const problems = [];
	for (const dir of declared) {
		if (!packages[dir] || !locked.includes(dir))
			problems.push(`${dir}: a declared workspace missing from package-lock.json`);
	}
	for (const dir of locked) {
		if (!declared.includes(dir)) problems.push(`${dir}: a locked workspace no longer declared`);
	}
	return problems;
}

/**
 * Lists the "imports" of a package.json whose target leaves the package: Node refuses
 * them, whatever a bundler accepts. Another package is named by its name.
 * @param {string} dir The package's folder.
 * @param {{imports?: Record<string, unknown>}} pkg Its package.json.
 * @returns {string[]} One message per target.
 */
function importProblems(dir, { imports = {} }) {
	const targets = (value) =>
		typeof value === 'object' && value ? Object.values(value).flatMap(targets) : [value];
	return Object.entries(imports).flatMap(([key, value]) =>
		targets(value)
			.filter((target) => typeof target === 'string' && target.split('/').includes('..'))
			.map((target) => `${dir}: « ${key} » leaves the package (${target})`)
	);
}
assert.deepEqual(importProblems('a', { imports: { '#x/*': './x/*', '#y': '@s/y' } }), []);
assert.equal(importProblems('a', { imports: { '#x/*': { default: '../x/*' } } }).length, 1);

// Self-tests over synthetic roots: the globs select what npm selects, a missing or
// stale entry is named.
const PATTERNS = ['alpha/*', '!alpha/video', 'beta/**', '!beta/x/web', '!beta/x/web/**'];
assert.deepEqual(
	workspaceFolders(PATTERNS, [
		'alpha/site',
		'alpha/video',
		'alpha/site/inner',
		'beta/x/catalog',
		'beta/x/web',
		'beta/x/web/sub',
		'tools'
	]),
	['alpha/site', 'beta/x/catalog']
);
const GOOD_LOCK = {
	packages: {
		'node_modules/@s/site': { resolved: 'alpha/site', link: true },
		'alpha/site': { name: '@s/site' }
	}
};
assert.deepEqual(lockProblems(['alpha/site'], GOOD_LOCK), []);
assert.deepEqual(lockProblems(['alpha/site', 'beta/x/catalog'], GOOD_LOCK), [
	'beta/x/catalog: a declared workspace missing from package-lock.json'
]);
assert.deepEqual(lockProblems([], GOOD_LOCK), [
	'alpha/site: a locked workspace no longer declared'
]);

// The real tree.
const root = repoPaths.REPO_ROOT;
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
const lock = JSON.parse(fs.readFileSync(path.join(root, 'package-lock.json'), 'utf8'));
const folders = execFileSync('git', ['ls-files', '-z', '--', '*package.json'], {
	maxBuffer: 64 * 1024 * 1024,
	cwd: root,
	encoding: 'utf8'
})
	.split('\0')
	.filter((file) => path.posix.basename(file) === 'package.json')
	.map((file) => path.posix.dirname(file))
	.filter((dir) => dir !== '.');
const outside = ['.', ...folders].flatMap((dir) =>
	importProblems(dir, JSON.parse(fs.readFileSync(path.join(root, dir, 'package.json'), 'utf8')))
);
assert.deepEqual(outside, [], 'name the other package instead: @ergopti/<name>/…');
const declared = workspaceFolders(manifest.workspaces || [], folders);
assert.ok(declared.length > 0, 'package.json declares no workspace this gate can see');
const problems = lockProblems(declared, lock);
assert.deepEqual(
	problems,
	[],
	`package-lock.json is out of step with the workspaces; run npm install --package-lock-only:\n${problems.join('\n')}`
);

console.log(`[OK] lockfile workspaces: ${declared.length} workspaces, each locked once.`);
