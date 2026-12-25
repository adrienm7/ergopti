// tools/test/test-package-api-release.cjs

/**
 * ==============================================================================
 * MODULE: Package API Release Refusal Tests
 * DESCRIPTION:
 * The « Publish packages » workflow refuses a package that breaks its released
 * API without a new major version. These plant a repository with two releases
 * of a small package and run the check and its command on it.
 *
 * ROOT CAUSE ENCODED:
 * The check was only run by the gate that packs every package of the tree,
 * which takes more than a minute and never meets a breaking change.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const Release = require('../ci/package-api-release.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const { MANIFEST_REL, rel } = require('../lib/repo-paths.cjs');

const CLI = path.join(__dirname, '..', 'ci', 'package-api-release.cjs');
const root = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), 'api-release-'));
const scratch = path.join(root, '.scratch');
const installed = path.join(root, '.installed');

const git = (...args) =>
	execFileSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@invalid', ...args], {
		cwd: root,
		encoding: 'utf8',
		env: isolatedGitEnv()
	}).trim();

function write(file, content) {
	fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
	fs.writeFileSync(path.join(root, file), content);
}

/** Commits one version of a package, with the functions it exports. */
function release(dir, version, names, more = {}) {
	const pkg = {
		name: '@ergopti/zz-planted',
		version,
		publishConfig: { exports: { '.': { types: './types/index.d.ts', default: './index.js' } } },
		exports: { '.': './index.js' },
		...more
	};
	write(`${dir}/package.json`, JSON.stringify(pkg));
	write(`${dir}/index.js`, names.map((name) => `export function ${name}() {}\n`).join(''));
	git('add', '-A');
	git('commit', '-q', '--no-gpg-sign', '--allow-empty', '-m', `${dir} ${version}`);
	return git('rev-parse', 'HEAD');
}

function history() {
	git('init', '-q');
	write('LICENSE', 'planted licence\n');
	release('old', '0.9.0', ['gone'], { private: true });
	const plain = { 'licence.txt': '../LICENSE' };
	const exported = { '.': { types: './types/index.d.ts', default: './index.js' } };
	const first = release('old', '1.0.0', ['one', 'two'], {
		publishConfig: { exports: exported, include: plain }
	});
	// The folder moves, and the same version is committed again.
	fs.renameSync(path.join(root, 'old'), path.join(root, 'pkg'));
	const moved = release('pkg', '1.0.0', ['one', 'two'], { description: 'moved' });
	// From 1.1.0 the package ships a file it names by an id of the paths manifest.
	// The released commit resolves the id by its own manifest, the checkout by
	// today's: the folder moved in between.
	const manifest = { schema: 1, roots: { docs: 'data' }, anchors: {} };
	write(MANIFEST_REL, JSON.stringify(manifest));
	write('data/owned.txt', 'owned');
	write(rel('docs', 'owned.txt'), 'owned');
	const include = { 'data.txt': '{docs}/owned.txt', 'licence.txt': '../LICENSE' };
	const exports = { '.': { types: './types/index.d.ts', default: './index.js' } };
	const second = release('pkg', '1.1.0', ['one', 'two', 'three'], {
		publishConfig: { exports, include }
	});
	const again = release('pkg', '1.1.0', ['one', 'two', 'three'], {
		publishConfig: { exports, include },
		description: 'again'
	});
	return { first, moved, second, again };
}

/** The last two versions, each at the commit that first gave it. */
function releases({ first, second, again }) {
	assert.deepEqual(Release.releases(root, 'pkg'), [
		{ commit: second, dir: 'pkg', version: '1.1.0' },
		{ commit: first, dir: 'old', version: '1.0.0' }
	]);
	release('pkg', '1.2.0', ['one', 'two', 'three']);
	assert.deepEqual(
		Release.releases(root, 'pkg').map((one) => one.version),
		['1.2.0', '1.1.0']
	);
	git('reset', '-q', '--hard', again);
	// A release before the package was private again is not one users hold.
	release('young', '0.1.0', ['one'], { private: true });
	const only = release('young', '1.0.0', ['one']);
	assert.deepEqual(Release.releases(root, 'young'), [
		{ commit: only, dir: 'young', version: '1.0.0' }
	]);
	git('reset', '-q', '--hard', again);
	const shallow = fs.mkdtempSync(path.join(root, 'shallow-'));
	execFileSync('git', ['clone', '-q', '--depth=1', `file://${root}`, shallow], {
		env: isolatedGitEnv()
	});
	assert.throws(() => Release.releases(shallow, 'pkg'), /fetch all of it/);
	fs.rmSync(shallow, { recursive: true, force: true });
}

/** A package is installed with the peers a user of it would install. */
function installation() {
	const work = fs.mkdtempSync(path.join(root, 'install-'));
	const staged = path.join(work, 'package');
	fs.mkdirSync(staged);
	const peerDependencies = {
		semver: '*',
		'@types/node': '*',
		'@ergopti/zz-peer': '*',
		'absent-peer': '*'
	};
	const manifest = { name: '@ergopti/zz-x', exports: { '.': './a.js' }, peerDependencies };
	fs.writeFileSync(path.join(staged, 'package.json'), JSON.stringify(manifest));
	execFileSync('tar', ['-czf', 'x.tgz', 'package'], { cwd: work });
	const project = path.join(work, 'project');
	const packed = { name: '@ergopti/zz-x', file: path.join(work, 'x.tgz') };
	const installed = Release.unpack(project, packed);
	const modules = path.join(project, 'node_modules');
	assert.deepEqual(installed, {
		folder: fs.realpathSync(path.join(modules, '@ergopti', 'zz-x')),
		exports: { '.': './a.js' }
	});
	assert.ok(fs.statSync(path.join(modules, 'semver', 'package.json')).isFile());
	assert.ok(fs.lstatSync(path.join(modules, 'semver')).isSymbolicLink());
	// A peer the repository does not install is left absent, however often it is asked for.
	assert.equal(fs.readdirSync(modules).includes('absent-peer'), false);
	assert.equal(fs.existsSync(path.join(modules, '@ergopti', 'zz-peer')), false);
	assert.ok(fs.statSync(path.join(modules, '@types', 'node', 'package.json')).isFile());
	// A second installation beside it leaves the peers in place.
	assert.equal(Release.unpack(project, packed).folder, installed.folder);
	fs.rmSync(work, { recursive: true, force: true });
	const imported = spawnSync(process.execPath, ['-e', `require(${JSON.stringify(CLI)})`], {
		encoding: 'utf8'
	});
	assert.deepEqual([imported.status, imported.stdout, imported.stderr], [0, '', '']);
}

/** The command, on the planted repository in place of the checkout. */
function command(modules, majors, args = []) {
	const preload = path.join(root, '.preload.cjs');
	fs.rmSync(installed, { force: true });
	const real = (name) => JSON.stringify(require.resolve(name));
	fs.writeFileSync(
		preload,
		`const patch = (file, more) => {
	require(file);
	require.cache[file].exports = { ...require.cache[file].exports, ...more };
};
const child = require('node:child_process');
const run = child.execFileSync;
child.execFileSync = (program, argv, options) => {
	// Which package is installed where, as the check unpacks each tarball.
	if (program === 'tar' && argv[0] === '-xzf')
		require('node:fs').appendFileSync(${JSON.stringify(installed)}, argv[3] + '\\n');
	return run(program, argv, options);
};
patch(${real('../lib/repo-paths.cjs')}, { REPO_ROOT: ${JSON.stringify(root)} });
patch(${real('../lib/modules.cjs')}, { loadModules: () => ${JSON.stringify(modules)} });
patch(${real('../ci/package-changesets.cjs')}, {
	check: () => ({ majors: new Set(${JSON.stringify(majors)}) })
});
`
	);
	fs.rmSync(scratch, { recursive: true, force: true });
	fs.mkdirSync(scratch);
	const result = spawnSync(process.execPath, ['--require', preload, CLI, ...args], {
		encoding: 'utf8',
		env: { ...isolatedGitEnv(), TMPDIR: scratch, TEMP: scratch, TMP: scratch }
	});
	// Every tree the check packs or installs is removed.
	const left = fs.readdirSync(scratch).filter((name) => name.startsWith('ergopti-'));
	assert.deepEqual(left, []);
	return result;
}

/** A second published package, to be installed beside the one compared. */
function neighbour() {
	release('other', '1.0.0', ['aside'], { name: '@ergopti/zz-other', private: true });
	const file = path.join(root, 'other', 'package.json');
	const pkg = JSON.parse(fs.readFileSync(file, 'utf8'));
	delete pkg.private;
	fs.writeFileSync(file, JSON.stringify(pkg));
	git('commit', '-q', '-a', '--no-gpg-sign', '-m', 'publish other');
}

const MODULES = [{ name: 'zz-planted', dir: 'pkg', kind: 'package' }];

async function refusals() {
	neighbour();
	const beside = [...MODULES, { name: 'zz-other', dir: 'other', kind: 'package' }];
	const both = command(beside, []);
	assert.equal(both.stdout, 'package-api-release: OK (2 published).\n', both.stderr);
	// Each project holds the compared package and the other published ones.
	const projects = {};
	for (const folder of fs.readFileSync(installed, 'utf8').split('\n').filter(Boolean)) {
		const [project, name] = folder.split(`${path.sep}node_modules${path.sep}@ergopti${path.sep}`);
		(projects[project] ||= []).push(name);
	}
	const next = Object.entries(projects).filter(([project]) => path.basename(project) === 'next');
	assert.equal(next.length, 2);
	for (const [project, names] of next) {
		assert.deepEqual(names.sort(), ['zz-other', 'zz-planted'], project);
	}
	// A waiting release that takes a function away.
	release('pkg', '1.1.1', ['one', 'three']);
	const refused = command(MODULES, [], ['pkg']);
	assert.equal(refused.status, 1, refused.stderr);
	assert.equal(refused.stdout, '');
	assert.match(refused.stderr, /^package-api-release: refused; add a major changeset or keep/);
	assert.match(refused.stderr, /\n {2}@ergopti\/zz-planted 1\.1\.1 breaks 1\.1\.0: .*two/);
	// The same change is accepted once a waiting changeset announces a new major.
	assert.deepEqual(await Release.unannounced(root, 'pkg', { major: true }), []);
	// A new major version of the checkout may break what it likes.
	release('pkg', '2.0.0', ['one']);
	const major = command(MODULES, []);
	assert.equal(major.stdout, 'package-api-release: OK (1 published).\n', major.stderr);
	release('pkg', '1.1.1', ['one', 'three']);
	const announced = command(MODULES, ['@ergopti/zz-planted']);
	assert.equal(announced.stdout, 'package-api-release: OK (1 published).\n', announced.stderr);
	const none = command(MODULES, [], ['elsewhere']);
	assert.equal(none.stdout, 'package-api-release: OK (0 published).\n', none.stderr);
	const failed = command([{ name: 'x', dir: 'absent', kind: 'package' }], []);
	assert.equal(failed.status, 1);
	assert.match(failed.stderr, /^package-api-release: ENOENT/);
	write('pkg/package.json', JSON.stringify({ name: '@ergopti/zz-planted', version: '2.0.0' }));
	const broken = command(MODULES, []);
	assert.equal(broken.status, 1);
	assert.match(broken.stderr, /^package-api-release: .*publishConfig\.exports\n$/);
}

(async () => {
	try {
		releases(history());
		installation();
		await refusals();
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
	console.log('Package API release refusals: passed.');
})().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});
