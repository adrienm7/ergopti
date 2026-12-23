// tools/lint/check-mount-edits.cjs

/**
 * ==============================================================================
 * MODULE: Mount Edit Gate
 * DESCRIPTION:
 * Refuses an edit of a module mount that is not in the package the mount
 * copies (restructure plan section 9.12). The next generation rewrites the
 * mount from the package, so such an edit is lost with every suite green: the
 * pre-commit regeneration itself undid a staged mount edit committed beside
 * any package file. The refusal names the tool that carries the edit over.
 *
 * FEATURES & RATIONALE:
 * 1. The staged check compares index blobs before the hook regenerates, so it
 *    sees exactly what would be committed.
 * 2. The range check reads each pushed commit, because git cherry-pick runs no
 *    pre-commit hook, and because a later regeneration hides the loss from the
 *    final tree: a commit's edit counts as lost while no later commit of the
 *    range changes its package file.
 * 3. Each commit is judged by its own manifest: a file that was no mount yet
 *    is an ordinary source.
 *
 * USAGE:
 *   node check-mount-edits.cjs --staged
 *   node check-mount-edits.cjs --range=<base>..<head>
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const { mountList } = require('../build/build-module-mounts.cjs');

const BACKPORT_TOOL = repoPaths.rel('tools', 'dev', 'coordinator', 'backport-mount-edits.cjs');
/** The index holds every tracked path once: about 2 MB today. */
const MAX_GIT_OUTPUT = 256 * 1024 * 1024;

/**
 * Runs git in a repository.
 * @param {string} root The repository root.
 * @param {string[]} args Arguments.
 * @returns {string} Standard output.
 * @throws {Error} When git fails.
 */
function git(root, args) {
	const run = spawnSync('git', args, { cwd: root, encoding: 'utf8', maxBuffer: MAX_GIT_OUTPUT });
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`git ${args[0]} failed: ${run.stderr.trim()}`);
	return run.stdout;
}

/**
 * Pairs a changed mount file with its package file and compares their blobs.
 * @param {string} file A changed path.
 * @param {{to: string, from: string[]}[]} mounts The expanded mounts.
 * @param {Map<string, string>} blobs Path to blob id, of the index or a commit.
 * @returns {{file: string, source: string} | null} The mismatch, or null.
 */
function mismatch(file, mounts, blobs) {
	// The innermost mount owns the file: a generated file mount sits in a folder mount.
	const owner = mounts
		.filter((mount) => file === mount.to || file.startsWith(`${mount.to}/`))
		.sort((a, b) => b.to.length - a.to.length)[0];
	if (!owner) return null;
	const sources = owner.from.map((from) => from + file.slice(owner.to.length));
	const source = sources.find((candidate) => blobs.has(candidate)) ?? sources[0];
	return blobs.get(file) === blobs.get(source) ? null : { file, source };
}

/**
 * The staged mount files whose package file is not staged with the same text.
 * @param {string} root The repository root.
 * @param {{to: string, from: string[]}[]} mounts The expanded mounts.
 * @returns {{file: string, source: string}[]} The mismatches.
 */
function stagedMismatches(root, mounts) {
	const changed = git(root, ['diff', '--cached', '--no-renames', '--name-only', '-z'])
		.split('\0')
		.filter((file) => file && mounts.some((m) => file === m.to || file.startsWith(`${m.to}/`)));
	if (!changed.length) return [];
	const blobs = new Map();
	for (const record of git(root, ['ls-files', '-s', '-z']).split('\0')) {
		const [head, file] = record.split('\t');
		if (file) blobs.set(file, head.split(' ')[1]);
	}
	return changed.map((file) => mismatch(file, mounts, blobs)).filter(Boolean);
}

/**
 * The mount edits a range of commits makes and never carries to the package.
 * @param {string} root The repository root.
 * @param {string} range `<base>..<head>`.
 * @returns {{commit: string, file: string, source: string}[]} The lost edits.
 */
function rangeMismatches(root, range) {
	const [, head] = /^(?:.*?)\.{2,3}(.+)$/.exec(range) ?? [];
	if (!head) throw new Error(`"${range}" is no <base>..<head> range.`);
	const today = mountsAt(root, head);
	if (!today.length) return [];
	const lost = [];
	const commits = git(root, [
		'log',
		'--format=%H',
		'--no-merges',
		range,
		'--',
		...today.map((mount) => mount.to)
	])
		.split('\n')
		.filter(Boolean);
	for (const commit of commits) {
		const mounts = mountsAt(root, commit);
		const changed = git(root, [
			'diff-tree',
			'-r',
			'--root',
			'--no-commit-id',
			'--no-renames',
			'--name-only',
			'-z',
			commit
		])
			.split('\0')
			.filter((file) => file && mounts.some((m) => file === m.to || file.startsWith(`${m.to}/`)));
		if (!changed.length) continue;
		const blobs = blobsAt(root, commit);
		for (const file of changed) {
			const found = mismatch(file, mounts, blobs);
			if (!found) continue;
			const later = git(root, [
				'log',
				'-1',
				'--format=%H',
				`${commit}..${head}`,
				'--',
				found.source
			]);
			if (!later.trim()) lost.push({ commit, ...found });
		}
	}
	return lost;
}

/** Every path of a commit and its blob id. */
function blobsAt(root, commit) {
	const blobs = new Map();
	for (const record of git(root, ['ls-tree', '-r', '-z', commit]).split('\0')) {
		const [head, file] = record.split('\t');
		if (file) blobs.set(file, head.split(' ')[2]);
	}
	return blobs;
}

/** The mounts a commit's own manifest declares. */
function mountsAt(root, commit) {
	return mountList(JSON.parse(git(root, ['show', `${commit}:${repoPaths.MANIFEST_REL}`])));
}

/**
 * The refusal of a list of mismatches, one line each, then what to run.
 * @param {{commit?: string, file: string, source: string}[]} found The mismatches.
 * @param {string} base What the back-port tool compares the tree with.
 * @returns {string[]} Lines for the console.
 */
function refusal(found, base) {
	return [
		'an edit of a generated module mount is not in its package, so the next generation undoes it:',
		...found.map(
			({ commit, file, source }) =>
				`   - ${commit ? `${commit.slice(0, 10)} ` : ''}${file} (package file: ${source})`
		),
		`Carry it over with: node ${BACKPORT_TOOL} --base=${base}`,
		'then add the package files it writes. If the package is the newer side, run npm run gen instead.'
	];
}

/**
 * Runs the gate from the command line.
 * @param {string[]} argv Arguments.
 * @returns {number} The exit code.
 */
function main(argv) {
	const root = repoPaths.REPO_ROOT;
	const range = argv.length === 1 && /^--range=(.+)$/.exec(argv[0])?.[1];
	if (!range && !(argv.length === 1 && argv[0] === '--staged'))
		throw new Error('usage: check-mount-edits.cjs --staged | --range=<base>..<head>');
	const found = range ? rangeMismatches(root, range) : stagedMismatches(root, mountList());
	if (!found.length) return 0;
	const base = range ? `${found.at(-1).commit.slice(0, 10)}^` : 'HEAD';
	for (const line of refusal(found, base)) console.error(line);
	return 1;
}

if (require.main === module) {
	try {
		process.exitCode = main(process.argv.slice(2));
	} catch (error) {
		console.error(`check-mount-edits: ${error.message}`);
		process.exitCode = 2;
	}
}

module.exports = { stagedMismatches, rangeMismatches, refusal };
