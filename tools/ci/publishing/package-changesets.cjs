// tools/ci/publishing/package-changesets.cjs

/**
 * ==============================================================================
 * MODULE: Package Changesets
 * DESCRIPTION:
 * A published package tells its users what changed: every change to a file it
 * ships comes with a changeset (.changeset/*.md), which `npm run
 * version:packages` turns into a version and a CHANGELOG.md entry. This check
 * reads the waiting changesets, refuses a malformed one, and with a range names
 * the published packages it changes without one.
 *
 * FEATURES & RATIONALE:
 * 1. Published packages only (no "private"): a private one is versioned by its
 *    first publication, so its changes need no entry before.
 * 2. Shipped files only: tests, docs and the README of a package change nothing
 *    for its users. "files" of its package.json says what it ships.
 * 3. Pure core: the functions take a file reader and a list of changed files, so
 *    the gate feeds them planted packages.
 *
 * USAGE:
 *     node package-changesets.cjs                          check the waiting files
 *     node package-changesets.cjs --range <base>..<head>   and what the range changes
 * ==============================================================================
 */

'use strict';

const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const { loadModules } = require('../../lib/modules/modules.cjs');
const { REPO_ROOT } = require('../../lib/repo-paths.cjs');

const FOLDER = '.changeset';
const FRONT_MATTER = /^---\n([\s\S]*?)\n---\n([\s\S]*)$/;
const RELEASE = /^["']?(@[a-z0-9-]+\/[a-z0-9-]+)["']?: (patch|minor|major)$/;
// What a package ships without changing anything for its users.
const NOT_A_CHANGE = new Set(['README.md', 'CHANGELOG.md', 'LICENSE']);

/**
 * The packages npm holds or will hold: those that left "private".
 * @param {{dir: string, kind: string}[]} modules The module registry.
 * @param {(rel: string) => string|null} readFile Reads a repository file, null when absent.
 * @returns {{name: string, dir: string, files: string[]}[]} Packages.
 */
function publishedPackages(modules, readFile) {
	return modules
		.filter((module) => module.kind !== 'app')
		.map(({ dir }) => ({
			dir,
			pkg: JSON.parse(readFile(`${dir}/package.json`) ?? '{"private":true}')
		}))
		.filter(({ pkg }) => pkg.private !== true)
		.map(({ dir, pkg }) => ({ name: pkg.name, dir, files: pkg.files }));
}

/**
 * Reads one changeset.
 * @param {string} file Its path, for the messages.
 * @param {string} text Its content.
 * @param {Set<string>} names The published packages.
 * @returns {{file: string, packages: string[], majors: string[], problems: string[]}} What
 *   it says; majors: the packages it releases a new major version of.
 */
function readChangeset(file, text, names) {
	const match = FRONT_MATTER.exec(text.replaceAll('\r\n', '\n'));
	if (!match)
		return {
			file,
			packages: [],
			majors: [],
			problems: [`${file}: no front matter; run npm run changeset`]
		};
	const releases = match[1].split('\n').map((line) => RELEASE.exec(line.trim()));
	const packages = releases.filter(Boolean).map((release) => release[1]);
	const unknown = packages.filter((name) => !names.has(name));
	const problems = [
		releases.includes(null) && `${file}: a line is not « "@ergopti/name": patch|minor|major »`,
		unknown.length > 0 && `${file}: not a published package: ${unknown.join(', ')}`,
		match[2].trim() === '' && `${file}: says nothing about the change`
	].filter(Boolean);
	const majors = releases.filter((one) => one?.[2] === 'major').map((release) => release[1]);
	return { file, packages, majors, problems };
}

/**
 * Whether a package ships a file of its folder.
 * @param {string[]} files The "files" of its package.json; "!" leaves a path out.
 * @param {string} rel The file, relative to the package.
 * @returns {boolean}
 */
function ships(files, rel) {
	const covers = (entry) => rel === entry || rel.startsWith(`${entry.replace(/\/$/, '')}/`);
	if (NOT_A_CHANGE.has(rel)) return false;
	const [out, kept] = [
		files.filter((one) => one[0] === '!'),
		files.filter((one) => one[0] !== '!')
	];
	return kept.some(covers) && !out.some((entry) => covers(entry.slice(1)));
}

/**
 * The published packages a change touches without a changeset or a new version.
 * @param {ReturnType<typeof publishedPackages>} packages The published packages.
 * @param {string[]} changed Changed files, repository-relative.
 * @param {ReturnType<typeof readChangeset>[]} changesets The waiting changesets.
 * @returns {string[]} One message per package.
 */
function undocumented(packages, changed, changesets) {
	const told = new Set(
		changesets.filter(({ file }) => changed.includes(file)).flatMap((one) => one.packages)
	);
	return packages
		.filter(({ name }) => !told.has(name))
		.filter(({ dir }) => !changed.includes(`${dir}/CHANGELOG.md`))
		.map(({ name, dir, files }) => ({
			name,
			first: changed.find(
				(file) => file.startsWith(`${dir}/`) && ships(files, file.slice(dir.length + 1))
			)
		}))
		.filter(({ first }) => first)
		.map(
			({ name, first }) => `${name}: ${first} changed without a changeset; run npm run changeset`
		);
}

/**
 * The files of a range, additions and removals included.
 * @param {string} range `base..head`.
 * @returns {string[]} Repository-relative paths.
 */
function changedFiles(range) {
	const args = ['diff', '--name-only', '--no-renames', '-z', range.replace('..', '...')];
	const output = execFileSync('git', args, {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: 1 << 28
	});
	return output.split('\0').filter(Boolean);
}

/**
 * Checks the repository.
 * @param {string} [range] `base..head`; the waiting files alone without it.
 * @returns {{waiting: number, majors: Set<string>, problems: string[]}} What was read, the
 *   packages a waiting changeset gives a new major version, and what is refused.
 */
function check(range) {
	const read = (rel) => {
		const file = path.join(REPO_ROOT, rel);
		return fs.existsSync(file) ? fs.readFileSync(file, 'utf8') : null;
	};
	const packages = publishedPackages(loadModules(REPO_ROOT), read);
	const names = new Set(packages.map(({ name }) => name));
	const changesets = fs
		.readdirSync(path.join(REPO_ROOT, FOLDER))
		.filter((name) => name.endsWith('.md') && name !== 'README.md')
		.map((name) => `${FOLDER}/${name}`)
		.map((file) => readChangeset(file, read(file), names));
	const problems = changesets.flatMap((changeset) => changeset.problems);
	if (range) problems.push(...undocumented(packages, changedFiles(range), changesets));
	const majors = new Set(changesets.flatMap((changeset) => changeset.majors));
	return { waiting: changesets.length, majors, problems };
}

if (require.main === module) {
	const [flag, range, ...rest] = process.argv.slice(2);
	if (rest.length || (flag !== undefined && (flag !== '--range' || !range))) {
		process.stderr.write('usage: package-changesets.cjs [--range <base>..<head>]\n');
		process.exit(2);
	}
	const { waiting, problems } = check(range);
	if (problems.length) {
		process.stderr.write(`package-changesets: refused.\n  ${problems.join('\n  ')}\n`);
		process.exit(1);
	}
	process.stdout.write(`package-changesets: OK (${waiting} waiting).\n`);
}

module.exports = Object.freeze({
	FOLDER,
	publishedPackages,
	readChangeset,
	ships,
	undocumented,
	check
});
