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
 *    sees exactly what would be committed. It judges every mount, not only the
 *    files that differ from HEAD: git cherry-pick runs no hook, so an amended pick
 *    already holds the edit, and the next regeneration undid it (2026-12-25).
 * 2. The range check reads each pushed commit, because git cherry-pick runs no
 *    pre-commit hook, and because a later regeneration hides the loss from the
 *    final tree. A commit's edit is carried over once a later commit of the range
 *    makes the same edit in the package file. Any later change of that file was
 *    enough until 2026-12-25, when a folder move hid the loss of four lines. A
 *    commit that edits both files is sound when they differ by white space alone.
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
const { mountList } = require('../build/mounts/build-module-mounts.cjs');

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
	// In English whatever the user's language: its message becomes this check's.
	const env = { ...process.env, LC_ALL: 'C' };
	const run = spawnSync('git', args, {
		cwd: root,
		env,
		encoding: 'utf8',
		maxBuffer: MAX_GIT_OUTPUT
	});
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`git ${args[0]} failed: ${run.stderr.trim()}`);
	return run.stdout;
}

/** The entries of a list git ends with a separator after each one. */
const records = (text, separator = '\0') => text.split(separator).slice(0, -1);

/** The blob id of each path of « <mode> ... \t<path> » records, the id in the given column. */
const blobMap = (text, column) =>
	new Map(
		records(text)
			.map((record) => record.split('\t'))
			.map(([head, file]) => [file, head.split(' ')[column]])
	);

/**
 * The mount files among changed paths, each with the mount that owns it.
 * @param {string[]} names The paths.
 * @param {{to: string, from: string[]}[]} mounts The expanded mounts.
 * @returns {{file: string, owner: {to: string, from: string[]}}[]} The mount files.
 */
function mountFiles(names, mounts) {
	// The innermost mount owns the file: a generated file mount sits in a folder mount.
	const innermost = [...mounts].sort((a, b) => b.to.length - a.to.length);
	return names
		.map((file) => ({
			file,
			owner: innermost.find((mount) => file === mount.to || file.startsWith(`${mount.to}/`))
		}))
		.filter(({ owner }) => owner);
}

/**
 * Pairs a changed mount file with its package file and compares their blobs.
 * @param {{file: string, owner: {to: string, from: string[]}}} changed A mount file.
 * @param {Map<string, string>} blobs Path to blob id, of the index or a commit.
 * @returns {{file: string, source: string} | null} The mismatch, or null.
 */
function mismatch({ file, owner }, blobs) {
	const sources = owner.from.map((from) => from + file.slice(owner.to.length));
	const source = sources.find((candidate) => blobs.has(candidate)) ?? sources[0];
	return blobs.get(file) === blobs.get(source) ? null : { file, source };
}

/**
 * The mount files the index holds, or drops, unlike their package file.
 * @param {string} root The repository root.
 * @param {{to: string, from: string[]}[]} mounts The expanded mounts.
 * @returns {{file: string, source: string}[]} The mismatches.
 */
function stagedMismatches(root, mounts) {
	// A cherry-pick runs no hook: an amended one already holds its edit in HEAD, so the
	// whole index is judged, not only what is staged.
	const blobs = blobMap(git(root, ['ls-files', '-s', '-z']), 1);
	const deleted = git(root, [
		'diff',
		'--cached',
		'--no-renames',
		'--name-only',
		'--diff-filter=D',
		'-z'
	]);
	return mountFiles([...blobs.keys(), ...records(deleted)].sort(), mounts)
		.map((entry) => mismatch(entry, blobs))
		.filter(Boolean);
}

/**
 * The lines a commit adds to and removes from one file, counted, blank ones left out.
 * @param {string} root The repository root.
 * @param {string} commit The commit.
 * @param {string} file The path.
 * @returns {Map<string, number>} Count by line, its sign first; one entry for a binary file.
 */
function editOf(root, commit, file) {
	const diff = git(root, [
		'diff-tree',
		'-p',
		'--root',
		'--no-commit-id',
		'--no-renames',
		'--no-ext-diff',
		'-U0',
		commit,
		'--',
		file
	]);
	const lines = new Map();
	let inHunk = false;
	for (const line of diff.split('\n')) {
		if (line.startsWith('@@')) inHunk = true;
		else if (inHunk ? /^[+-]\s*\S/.test(line) : line.startsWith('Binary files'))
			lines.set(inHunk ? line : 'binary', (lines.get(line) ?? 0) + 1);
	}
	return lines;
}

/**
 * Whether a commit's mount file and package file hold the same text, white space aside.
 * @param {string} root The repository root.
 * @param {string} commit The commit.
 * @param {{file: string, source: string}} found Both paths.
 * @returns {boolean} False when the commit deletes one of them.
 */
function sameButLayout(root, commit, { file, source }) {
	const [copy, original] = [file, source].map((name) => {
		if (!git(root, ['ls-tree', '--name-only', commit, '--', name]).trim()) return null;
		return git(root, ['show', `${commit}:${name}`]).replace(/\s+/g, '');
	});
	return copy !== null && copy === original;
}

/**
 * Whether a commit after another makes the same edit in the package file.
 * @param {string} root The repository root.
 * @param {string} commit The commit that edits the mount.
 * @param {string} head The end of the range.
 * @param {{file: string, source: string}} found The edited mount file and its package file.
 * @returns {boolean}
 */
function isCarriedOver(root, commit, head, { file, source }) {
	const edit = [...editOf(root, commit, file)];
	return git(root, ['log', '--format=%H', '--no-merges', `${commit}..${head}`, '--', source])
		.split('\n')
		.filter(Boolean)
		.some((later) => {
			const made = editOf(root, later, source);
			return edit.every(([line, count]) => (made.get(line) ?? 0) >= count);
		});
}

/**
 * The mount edits a range of commits makes and never carries to the package.
 * @param {string} root The repository root.
 * @param {string} range `<base>..<head>`.
 * @returns {{commit: string, file: string, source: string}[]} The lost edits.
 */
function rangeMismatches(root, range) {
	const [, head] = /\.{2,3}(.+)$/.exec(range) ?? [];
	if (!head) throw new Error(`"${range}" is no <base>..<head> range.`);
	const today = mountsAt(root, head);
	if (!today.length) return [];
	const lost = [];
	const commits = records(
		git(root, ['log', '--format=%H', range, '--', ...today.map((mount) => mount.to)]),
		'\n'
	);
	for (const commit of commits) {
		const names = records(
			git(root, [
				'diff-tree',
				'-r',
				'--root',
				'--no-commit-id',
				'--no-renames',
				'--name-only',
				'-z',
				commit
			])
		);
		const changed = mountFiles(names, mountsAt(root, commit));
		const blobs = blobMap(git(root, ['ls-tree', '-r', '-z', commit]), 2);
		for (const entry of changed) {
			const found = mismatch(entry, blobs);
			if (!found || (names.includes(found.source) && sameButLayout(root, commit, found))) continue;
			if (!isCarriedOver(root, commit, head, found)) lost.push({ commit, ...found });
		}
	}
	return lost;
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
 * What the back-port tool must compare the tree with to see the staged edits: HEAD,
 * or the parent of the commit that made one when HEAD already holds it.
 * @param {string} root The repository root.
 * @param {{file: string}[]} found The mismatches.
 * @returns {string} A commit-ish.
 */
function stagedBase(root, found) {
	const paths = found.map(({ file }) => file);
	if (git(root, ['diff', '--cached', '--name-only', '--', ...paths]).trim()) return 'HEAD';
	return `${git(root, ['log', '-1', '--format=%h', '--', ...paths]).trim()}^`;
}

/**
 * Runs the gate from the command line.
 * @param {string[]} argv Arguments.
 * @param {{root?: string, mounts?: {to: string, from: string[]}[]}} [input] The checkout and its
 *   mounts; this repository's by default.
 * @returns {number} The exit code.
 */
function main(argv, { root = repoPaths.REPO_ROOT, mounts } = {}) {
	const range = argv.length === 1 && /^--range=(.+)$/.exec(argv[0])?.[1];
	if (!range && !(argv.length === 1 && argv[0] === '--staged'))
		throw new Error('usage: check-mount-edits.cjs --staged | --range=<base>..<head>');
	const found = range
		? rangeMismatches(root, range)
		: stagedMismatches(root, mounts ?? mountList());
	if (!found.length) return 0;
	const base = range ? `${found.at(-1).commit.slice(0, 10)}^` : stagedBase(root, found);
	for (const line of refusal(found, base)) console.error(line);
	return 1;
}

/**
 * Runs main and turns a failure into its message and code 2.
 * @param {string[]} argv Arguments.
 * @param {{root?: string}} [input] As for main.
 * @returns {number} The exit code.
 */
function run(argv, input) {
	try {
		return main(argv, input);
	} catch (error) {
		console.error(`check-mount-edits: ${error.message}`);
		return 2;
	}
}

if (require.main === module) process.exitCode = run(process.argv.slice(2));

module.exports = { stagedMismatches, stagedBase, rangeMismatches, refusal, run };
