// tools/dev/coordinator/backport-mount-edits.cjs

/**
 * ==============================================================================
 * MODULE: Mount Edit Back-port
 * DESCRIPTION:
 * Carries the edits a commit made inside a module mount into the package the
 * mount copies (restructure plan section 9.12). A branch born before a module
 * moved into its package edits the old path. That path still exists, as the
 * generated copy, so Git sees no rename: the commit cherry-picks cleanly onto
 * the copy, the package keeps the old text, and the next `npm run gen`
 * silently undoes the work.
 *
 * FEATURES & RATIONALE:
 * 1. A three-way merge: the mount before the commit is the base, the mount
 *    after it one side, the package file the other, so an edit the package
 *    received meanwhile is kept.
 * 2. Added and deleted files follow too: an added file goes to the source
 *    folder its neighbours come from, a deleted one leaves the package.
 * 3. Fail fast, before any write: a conflict, an edit of a generated copy
 *    (its generator owns it) or an added file with two possible homes stops
 *    the run and names every such file, and the tree is left as it was.
 * 4. Idempotent: a package file that already holds the mount's text, or a
 *    commit that touched no mount, changes nothing.
 *
 * USAGE:
 *   node backport-mount-edits.cjs [--base=<revision>] [--check]
 *
 * --base  the tree before the edits (default HEAD^, for one cherry-picked commit;
 *         the batch's start after a list of them). The working tree is the result.
 * --check writes nothing and exits 1 when a package file misses an edit.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const {
	mountList,
	mountFiles,
	writeMounts
} = require('../../build/mounts/build-module-mounts.cjs');

const DEFAULT_BASE = 'HEAD^';
/** Why an edit of a generated file's mount is refused. */
const GENERATED_COPY = 'a generated copy: change the generator instead';
/** Largest file git may print: the shipped dictionaries weigh a few megabytes. */
const MAX_GIT_OUTPUT = 256 * 1024 * 1024;

/**
 * Runs git in a repository.
 * @param {string} root The repository root.
 * @param {string[]} args Arguments.
 * @returns {Buffer} Standard output.
 * @throws {Error} When git fails.
 */
function git(root, args) {
	// In English whatever the user's language: its message becomes this tool's.
	const env = { ...process.env, LC_ALL: 'C' };
	const run = spawnSync('git', args, { cwd: root, env, maxBuffer: MAX_GIT_OUTPUT });
	if (run.error) throw run.error;
	if (run.status !== 0) throw new Error(`git ${args[0]} failed: ${run.stderr.toString().trim()}`);
	return run.stdout;
}

/**
 * The files that differ between a revision and the working tree under some
 * folders, new files included, ignored ones left out.
 * @param {string} root The repository root.
 * @param {string} base The revision.
 * @param {string[]} dirs Repository-relative folders or files.
 * @returns {string[]} Repository-relative POSIX paths.
 */
function changedFiles(root, base, dirs) {
	const names = (args) =>
		git(root, [...args, '-z', '--', ...dirs])
			.toString()
			.split('\0')
			.filter(Boolean);
	return [
		...new Set([
			...names(['diff', '--no-renames', '--name-only', base]),
			...names(['ls-files', '--others', '--exclude-standard'])
		])
	].sort();
}

/**
 * Merges the package's text and the mount's text over the mount's old text.
 * @param {Buffer} ours The package file.
 * @param {Buffer} base The mount file before the edits.
 * @param {Buffer} theirs The mount file after them.
 * @returns {Buffer | null} The merged bytes, or null on a conflict.
 */
function merge(ours, base, theirs) {
	if (ours.equals(base)) return theirs;
	const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'mount-backport-'));
	try {
		const files = [ours, base, theirs].map((bytes, index) => {
			const file = path.join(dir, String(index));
			fs.writeFileSync(file, bytes);
			return file;
		});
		const run = spawnSync('git', ['merge-file', '-p', ...files], { maxBuffer: MAX_GIT_OUTPUT });
		if (run.error) throw run.error;
		return run.status === 0 ? run.stdout : null;
	} finally {
		fs.rmSync(dir, { recursive: true, force: true });
	}
}

/**
 * The package file an added mount file belongs to: the same relative path
 * under the one source folder that already holds the nearest neighbours.
 * @param {string} file The added mount file.
 * @param {{to: string, from: string[], generated: boolean}[]} mounts The expanded mounts.
 * @param {{source: string, mount: string}[]} pairs Every mount file and its source.
 * @returns {{source: string} | {problem: string} | null} Null when no mount owns the folder.
 */
function homeOf(file, mounts, pairs) {
	const owner = mounts
		.filter((mount) => file.startsWith(`${mount.to}/`))
		.sort((a, b) => b.to.length - a.to.length)[0];
	if (!owner) return null;
	if (owner.generated) return { problem: GENERATED_COPY };
	const relative = file.slice(owner.to.length + 1);
	if (owner.from.length === 1) return { source: `${owner.from[0]}/${relative}` };
	// Merged sources: the neighbours of the same folder and extension say which one.
	const extension = path.posix.extname(file);
	for (let dir = path.posix.dirname(file); dir.length >= owner.to.length; ) {
		const neighbours = pairs.filter(
			(pair) =>
				path.posix.dirname(pair.mount) === dir && path.posix.extname(pair.mount) === extension
		);
		const homes = owner.from.filter((from) =>
			neighbours.some((pair) => pair.source.startsWith(`${from}/`))
		);
		if (homes.length === 1) return { source: `${homes[0]}/${relative}` };
		if (homes.length > 1) break;
		dir = path.posix.dirname(dir);
	}
	return { problem: `a new file with several possible homes (${owner.from.join(', ')})` };
}

/**
 * Decides what one changed mount file asks of its package file.
 * @param {{old: Buffer | null, now: Buffer | null, packaged: Buffer | null}} texts The
 *   mount file before and after the edits, and the package file (null: absent).
 * @param {string} source The package file, for the refusal.
 * @returns {{bytes: Buffer | null} | {problem: string} | null} The write (null
 *   bytes: a deletion), what stops it, or null when the package is already right.
 */
function decide({ old, now, packaged }, source) {
	if (now === null) {
		if (packaged === null) return null;
		const untouched = old === null || packaged.equals(old);
		return untouched ? { bytes: null } : { problem: `deleted, but ${source} changed meanwhile` };
	}
	if (packaged === null) return { bytes: now };
	const merged = packaged.equals(now) ? packaged : merge(packaged, old ?? Buffer.alloc(0), now);
	if (merged === null) return { problem: `conflicts with ${source}` };
	return merged.equals(packaged) ? null : { bytes: merged };
}

/**
 * Plans the package changes that carry the mount edits made since a revision.
 * @param {string} root The repository root.
 * @param {string} base The revision before the edits.
 * @param {{to: string, from: string[], generated: boolean}[]} mounts The expanded mounts.
 * @returns {{changes: {mount: string, source: string, bytes: Buffer | null}[],
 *   problems: string[]}} The package writes (null bytes: a deletion), and what
 * stops them.
 */
function plan(root, base, mounts) {
	const pairs = mountFiles(mounts, root);
	const sourceOf = new Map(pairs.map((pair) => [pair.mount, pair.source]));
	const made = mounts.filter((mount) => mount.generated);
	const generated = new Set(mountFiles(made, root).map((pair) => pair.mount));
	const read = (file) =>
		fs.existsSync(path.join(root, file)) ? fs.readFileSync(path.join(root, file)) : null;
	const readBase = (file) => {
		const args = ['cat-file', 'blob', `${base}:${file}`];
		const shown = spawnSync('git', args, { cwd: root, maxBuffer: MAX_GIT_OUTPUT });
		return shown.status === 0 ? shown.stdout : null;
	};
	const changes = [];
	const problems = [];
	const folders = mounts.map((mount) => mount.to);
	for (const file of changedFiles(root, base, folders)) {
		const now = read(file);
		// A mount file no package folder holds yet; gone on both sides, it is no work.
		if (!sourceOf.has(file) && now === null) continue;
		const known = sourceOf.get(file);
		const home = known ? { source: known } : homeOf(file, mounts, pairs);
		if (home === null) continue;
		const { source } = home;
		const step = source
			? decide({ old: readBase(file), now, packaged: read(source) }, source)
			: { problem: home.problem };
		if (step === null) continue;
		if (step.problem) problems.push(`${file}: ${step.problem}`);
		else if (generated.has(file)) problems.push(`${file}: ${GENERATED_COPY}`);
		else changes.push({ mount: file, source, bytes: step.bytes });
	}
	return { changes, problems };
}

/**
 * Writes the planned package files, then refreshes every mount from them.
 * @param {string} root The repository root.
 * @param {{source: string, bytes: Buffer | null}[]} changes The planned writes.
 * @param {{to: string, from: string[], generated: boolean}[]} mounts The expanded mounts.
 * @returns {void}
 */
function apply(root, changes, mounts) {
	for (const { mount, source, bytes } of changes) {
		const target = path.join(root, source);
		if (bytes === null) {
			fs.rmSync(target);
			continue;
		}
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, bytes);
		// The mount carries its source's mode, so an executable bit follows too.
		fs.chmodSync(target, fs.statSync(path.join(root, mount)).mode);
	}
	writeMounts(root, mounts);
}

/**
 * Runs the back-port from the command line.
 * @param {string[]} argv Arguments.
 * @returns {number} The exit code.
 */
function main(argv) {
	let base = DEFAULT_BASE;
	let check = false;
	for (const arg of argv) {
		if (arg === '--check') check = true;
		else if (/^--base=./.test(arg)) base = arg.slice('--base='.length);
		else throw new Error(`unknown argument ${arg}`);
	}
	const mounts = mountList();
	const { changes, problems } = plan(repoPaths.REPO_ROOT, base, mounts);
	for (const problem of problems) console.error(`  ${problem}`);
	if (problems.length) {
		console.error(`${problems.length} mount edit(s) need a hand; nothing was written.`);
		return 1;
	}
	for (const { source, bytes } of changes)
		console.log(`  ${bytes === null ? 'delete' : 'write'} ${source}`);
	if (check && changes.length) {
		console.error(`${changes.length} package file(s) miss an edit made in their mount.`);
		return 1;
	}
	if (!check) apply(repoPaths.REPO_ROOT, changes, mounts);
	console.log(`mount edits: ${changes.length} package file(s) ${check ? 'to write' : 'updated'}`);
	return 0;
}

if (require.main === module) {
	try {
		process.exitCode = main(process.argv.slice(2));
	} catch (error) {
		console.error(`backport-mount-edits: ${error.message}`);
		process.exitCode = 2;
	}
}

module.exports = { plan, apply, homeOf, merge };
