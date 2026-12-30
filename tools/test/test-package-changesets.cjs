// tools/test/test-package-changesets.cjs

/**
 * ==============================================================================
 * MODULE: Package Changesets Gate
 * DESCRIPTION:
 * A change to a published package reaches its CHANGELOG.md (maintainer,
 * 2026-12-17). This gate proves the check on planted packages, runs it on this
 * branch's commits, then runs the pinned Changesets tool on a copy of the real
 * workspaces: the version, the dependents and the changelog must come out as
 * the guide to publish a package promises.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { loadModules } = require('../lib/modules/modules.cjs');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { nearestMergeBase } = require('../lib/host/merge-bases.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');
const Changesets = require('../ci/publishing/package-changesets.cjs');

// 1/ The rules, on planted packages.
const FILES = {
	'p/public/package.json': {
		name: '@ergopti/zz',
		files: ['lib', 'README.md', '!lib/dev.js']
	},
	'p/private/package.json': { name: '@ergopti/yy', private: true, files: ['src'] }
};
const packages = Changesets.publishedPackages(
	[
		{ dir: 'p/public', kind: 'package' },
		{ dir: 'p/private', kind: 'package' },
		{ dir: 'p/none', kind: 'package' },
		{ dir: 'a/app', kind: 'app' }
	],
	(rel) => (rel in FILES ? JSON.stringify(FILES[rel]) : null)
);
assert.deepEqual(
	packages.map(({ name }) => name),
	['@ergopti/zz']
);
const names = new Set(['@ergopti/zz']);
const WAITING = `${Changesets.FOLDER}/a.md`;
const read = (text) => Changesets.readChangeset(WAITING, text, names);
const GOOD = '---\n"@ergopti/zz": minor\n---\n\nDraw the numeric keypad.\n';
assert.deepEqual(read(GOOD), {
	file: WAITING,
	packages: ['@ergopti/zz'],
	majors: [],
	problems: []
});
assert.deepEqual(read(GOOD.replace('minor', 'major')).majors, ['@ergopti/zz']);
for (const [text, reason] of [
	['Draw it.\n', /no front matter/],
	[GOOD.replace('minor', 'big'), /a line is not/],
	[GOOD.replace('zz', 'yy'), /not a published package: @ergopti\/yy/],
	['---\n"@ergopti/zz": patch\n---\n\n', /says nothing/]
])
	assert.match(read(text).problems.join('\n'), reason);

const missing = (changed, sets = []) => Changesets.undocumented(packages, changed, sets);
assert.match(missing(['p/public/lib/a.js']).join(), /zz: p\/public\/lib\/a\.js changed/);
assert.deepEqual(missing(['p/public/lib/a.js', WAITING], [read(GOOD)]), []);
assert.equal(
	missing(['p/public/lib/a.js'], [read(GOOD)]).length,
	1,
	'a changeset of an earlier change says nothing about this one'
);
assert.deepEqual(missing(['p/public/lib/a.js', 'p/public/CHANGELOG.md']), [], 'a release');
for (const quiet of ['tests/a.js', 'README.md', 'package.json', 'lib/dev.js', 'library.js'])
	assert.deepEqual(missing([`p/public/${quiet}`]), [], `${quiet} is no change for a user`);
assert.deepEqual(missing(['p/private/src/a.js']), []);

// 2/ This branch.
const git = (...args) => execFileSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8' }).trim();
const base = nearestMergeBase(
	(args) => spawnSync('git', args, { cwd: REPO_ROOT, encoding: 'utf8', maxBuffer: 1 << 28 }).stdout,
	'origin/dev',
	'HEAD'
);
// A shallow checkout has no base: the pre-push hook, on a full one, checked the range.
const range = base === '' ? undefined : `${base}..HEAD`;
assert.deepEqual(Changesets.check(range).problems, []);

// 3/ The tool, on the real workspaces with their prepared packages published.
const copy = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-changesets-'));
try {
	const listed = git('ls-files', '-z', '--', 'package.json', '*/package.json', '*/CHANGELOG.md');
	// The tool knows npm workspaces by their lockfile.
	const own = [`${Changesets.FOLDER}/config.json`, 'package-lock.json'];
	for (const file of [...own, ...listed.split('\0').filter(Boolean)]) {
		if (!fs.existsSync(path.join(REPO_ROOT, file))) continue;
		fs.mkdirSync(path.join(copy, path.dirname(file)), { recursive: true });
		fs.copyFileSync(path.join(REPO_ROOT, file), path.join(copy, file));
	}
	const waiting = path.join(copy, Changesets.FOLDER);
	const json = (dir) => JSON.parse(fs.readFileSync(path.join(copy, dir, 'package.json'), 'utf8'));
	const dirs = loadModules(REPO_ROOT).map(({ dir }) => dir);
	const byName = new Map(dirs.map((dir) => [json(dir).name, dir]));
	for (const dir of dirs) {
		const { private: _private, ...pkg } = json(dir);
		if (pkg.publishConfig)
			fs.writeFileSync(path.join(copy, dir, 'package.json'), JSON.stringify(pkg, null, '\t'));
	}
	const [keyviz, layouts] = ['keyviz', 'layouts'].map((name) => byName.get(`@ergopti/${name}`));
	const internal = dirs.find((dir) => json(dir).private);
	const internalVersion = json(internal).version;
	const before = json(keyviz).version;
	fs.writeFileSync(path.join(waiting, 'z.md'), GOOD.replace('zz', 'keyviz'));
	const env = isolatedGitEnv();
	execFileSync('git', ['init', '-q', '-b', 'dev'], { cwd: copy, env });
	const tool = path.join(path.dirname(require.resolve('@changesets/cli/package.json')), 'bin.js');
	const run = spawnSync(process.execPath, [tool, 'version'], { cwd: copy, env, encoding: 'utf8' });
	assert.equal(run.status, 0, run.stdout + run.stderr);

	const [major, minor] = before.split('.').map(Number);
	const after = `${major}.${minor + 1}.0`;
	assert.equal(json(keyviz).version, after, 'a minor change bumps the minor version');
	assert.equal(json(layouts).dependencies['@ergopti/keyviz'], after, 'its dependents follow');
	assert.equal(json(internal).version, internalVersion, 'a private package keeps its version');
	const changelog = fs.readFileSync(path.join(copy, keyviz, 'CHANGELOG.md'), 'utf8');
	assert.ok(
		changelog.startsWith(`<!-- ${keyviz}/CHANGELOG.md -->\n\n# @ergopti/keyviz\n\n## ${after}\n`),
		'the new entry comes first, under the title'
	);
	assert.match(changelog, /Draw the numeric keypad\./);
	assert.ok(!fs.existsSync(path.join(waiting, 'z.md')), 'the changeset is spent');
} finally {
	fs.rmSync(copy, { recursive: true, force: true });
}

console.log('\x1b[32m[OK] changes of published packages reach their changelog.\x1b[0m');
