// tools/ci/publishing/package-api-release.cjs

/**
 * ==============================================================================
 * MODULE: Package API Release Check
 * DESCRIPTION:
 * Refuses to release a change that breaks the programs written against the
 * published version of a package, unless its next version is a new major one.
 *
 * FEATURES & RATIONALE:
 * 1. The released sources come from Git: the commit that gave the package its
 *    version is packed again, so no copy of the declarations is kept here and no
 *    network is needed. A folder moved since is followed by its history.
 * 2. Two releases are compared with the checkout: the current version, which a
 *    waiting changeset raises, and the one before, for the commit that raises it.
 * 3. A package still « private » was never released, so it may change freely.
 *
 * USAGE: node package-api-release.cjs [<package folder> ...]
 *   Every published package without a folder. Needs the whole history.
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const semver = require('semver');
const { loadModules } = require('../../lib/modules/modules.cjs');
const { MANIFEST_REL, REPO_ROOT, resolveIds } = require('../../lib/repo-paths.cjs');
const { breakingChanges } = require('../../lib/modules/package-api.cjs');
const Changesets = require('./package-changesets.cjs');
const { ownedFile, packPackage } = require('./pack-package.cjs');

const OUTPUT_LIMIT = 1 << 28;
const MODULES = 'node_modules';

/**
 * Runs Git in a repository.
 * @param {string} root The repository.
 * @param {string[]} args Its arguments.
 * @returns {Buffer} Its output.
 */
function git(root, args) {
	return execFileSync('git', args, { cwd: root, maxBuffer: OUTPUT_LIMIT });
}

/**
 * The commits that released the last two versions of a package, newest first.
 * @param {string} root The repository.
 * @param {string} dir The package's folder, repository-relative.
 * @returns {{commit: string, dir: string, version: string}[]} Each release, and the folder the
 *   package had then.
 */
function releases(root, dir) {
	if (git(root, ['rev-parse', '--is-shallow-repository']).toString().trim() === 'true')
		throw new Error('the released versions are read from the history: fetch all of it');
	const args = ['log', '--follow', '--name-only', '--format=%x00%H', '--', `${dir}/package.json`];
	const found = [];
	for (const entry of git(root, args).toString().split('\0').slice(1)) {
		const [commit, file] = entry.split('\n').filter(Boolean);
		const pkg = JSON.parse(git(root, ['show', `${commit}:${file}`]).toString());
		if (pkg.private) break;
		const release = { commit, dir: path.posix.dirname(file), version: pkg.version };
		if (found.at(-1)?.version === pkg.version) found[found.length - 1] = release;
		else if (found.length === 2) break;
		else found.push(release);
	}
	return found;
}

/**
 * Unpacks a package as an installation would.
 * @param {string} project The project that uses it.
 * @param {{name: string, file: string}} packed Its tarball.
 * @returns {{folder: string, exports: Record<string, unknown>}} The installed package.
 */
function unpack(project, { name, file }) {
	const folder = path.join(project, MODULES, ...name.split('/'));
	fs.mkdirSync(folder, { recursive: true });
	execFileSync('tar', ['-xzf', path.basename(file), '-C', folder, '--strip-components=1'], {
		cwd: path.dirname(file)
	});
	const pkg = JSON.parse(fs.readFileSync(path.join(folder, 'package.json'), 'utf8'));
	// A peer the user installs: the repository's own copy stands for it.
	for (const peer of Object.keys(pkg.peerDependencies ?? {})) {
		const link = path.join(project, MODULES, ...peer.split('/'));
		const source = path.join(REPO_ROOT, MODULES, ...peer.split('/'));
		// A link to a peer the repository lacks would dangle, and the next package
		// naming that peer would fail to write it again.
		if (peer.startsWith('@ergopti/') || fs.existsSync(link) || !fs.existsSync(source)) continue;
		fs.mkdirSync(path.dirname(link), { recursive: true });
		fs.symlinkSync(source, link, 'junction');
	}
	return { folder: fs.realpathSync(folder), exports: pkg.exports };
}

/**
 * Packs a package as it was at a commit.
 * @param {string} root The repository.
 * @param {{commit: string, dir: string}} release The commit, and the package's folder then.
 * @param {string} work A temporary folder.
 * @returns {ReturnType<typeof packPackage>} Its tarball.
 */
async function packRelease(root, { commit, dir }, work) {
	const tree = path.join(work, `tree-${commit}`);
	fs.mkdirSync(tree, { recursive: true });
	const text = git(root, ['show', `${commit}:${dir}/package.json`]).toString();
	const { include = {} } = JSON.parse(text).publishConfig;
	const files = Object.values(include);
	// The ids name folders of that commit, which may have moved since.
	const places = files.some((file) => file.startsWith('{'))
		? resolveIds(JSON.parse(git(root, ['show', `${commit}:${MANIFEST_REL}`]).toString()))
		: {};
	const from = { root: tree, places };
	const owned = files
		.map((file) => path.relative(tree, ownedFile(path.join(tree, dir), file, from)))
		.map((file) => file.split(path.sep).join('/'));
	const archive = git(root, ['archive', '--format=tar', commit, dir, ...owned]);
	execFileSync('tar', ['-xf', '-', '-C', tree], { input: archive });
	return packPackage(path.join(tree, dir), tree, { tree: from });
}

/**
 * Compares a published package with its last two releases.
 * @param {string} root The repository.
 * @param {string} dir The package's folder, repository-relative.
 * @param {{major: boolean, neighbors?: {name: string, file: string}[]}} context Whether a
 *   waiting changeset gives it a new major version, and the tarballs of the other packages.
 * @returns {Promise<string[]>} Each breaking change no major version announces.
 */
async function unannounced(root, dir, { major, neighbours = [] }) {
	if (major) return [];
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-api-'));
	const install = (name, packed) => {
		const project = path.join(work, name);
		for (const other of neighbours) if (other.name !== packed.name) unpack(project, other);
		return unpack(project, packed);
	};
	try {
		const packed = await packPackage(path.join(root, dir), work);
		const next = install('next', packed);
		const problems = [];
		for (const release of releases(root, dir)) {
			if (semver.major(packed.version) > semver.major(release.version)) continue;
			const released = install(release.version, await packRelease(root, release, work));
			for (const change of breakingChanges(released, next))
				problems.push(`${packed.name} ${packed.version} breaks ${release.version}: ${change}`);
		}
		return problems;
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

/**
 * Checks published packages of the repository.
 * @param {string[]} [dirs] Their folders; every published package without them.
 * @returns {Promise<{checked: number, problems: string[]}>} What was compared and refused.
 */
async function check(dirs) {
	const read = (rel) => fs.readFileSync(path.join(REPO_ROOT, rel), 'utf8');
	const published = Changesets.publishedPackages(loadModules(REPO_ROOT), read);
	const chosen = dirs ? published.filter(({ dir }) => dirs.includes(dir)) : published;
	const { majors } = Changesets.check();
	const work = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-api-all-'));
	try {
		const neighbours = [];
		for (const { dir } of published)
			neighbours.push(await packPackage(path.join(REPO_ROOT, dir), work));
		const problems = [];
		for (const { name, dir } of chosen)
			problems.push(
				...(await unannounced(REPO_ROOT, dir, { major: majors.has(name), neighbours }))
			);
		return { checked: chosen.length, problems };
	} finally {
		fs.rmSync(work, { recursive: true, force: true });
	}
}

if (require.main === module) {
	const dirs = process.argv.slice(2);
	check(dirs.length ? dirs : undefined).then(
		({ checked, problems }) => {
			if (problems.length) {
				process.stderr.write(
					`package-api-release: refused; add a major changeset or keep the API.\n  ${problems.join('\n  ')}\n`
				);
				process.exitCode = 1;
				return;
			}
			process.stdout.write(`package-api-release: OK (${checked} published).\n`);
		},
		(error) => {
			process.stderr.write(`package-api-release: ${error.message}\n`);
			process.exitCode = 1;
		}
	);
}

module.exports = Object.freeze({ releases, unpack, unannounced, check });
