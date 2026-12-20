// tools/build/build-module-mounts.cjs

/**
 * ==============================================================================
 * MODULE: Module Mounts
 * DESCRIPTION:
 * A package under packages/ can hold code the app tree still serves from its
 * old folder: the three WebView hosts open pages under _shared/ui, inline or
 * serve their scripts by relative path, the release ships that tree, and the
 * site publishes it (restructure plan section 9.12). manifest/paths.json lists
 * these places in `mounts`: each `to` folder receives an exact copy of the
 * files of its `from` folders, merged. The package stays the one source; the
 * mount is generated, tracked and checked like any other generated output.
 *
 * FEATURES & RATIONALE:
 * 1. Exact bytes: a mount file is its source file, copied, mode included, so
 *    every consumer reads what it read before the move and Git stores the two
 *    paths as one blob.
 * 2. One owner: a mount folder holds only mount files. Another file there
 *    (a hand edit's new file, or a copy whose source was deleted) is removed.
 * 3. Fail fast: an unknown path id, a missing source folder, two sources
 *    naming the same mount file, or a source inside a mount stop the run.
 * 4. One list: `mountOutputs()` feeds the generator registry, so the no-drift
 *    gate refuses a mount edited by hand.
 *
 * USAGE:  npm run gen (the registry runs this file), or node this file
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');

/** Folder names a source walk never enters: dependencies and dot folders. */
const SKIPPED_DIRS = new Set(['node_modules']);

/**
 * The declared mounts, their templates expanded.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {{to: string, from: string[]}[]} Repository-relative POSIX paths.
 * @throws {Error} When a mount is malformed or names an unknown path id.
 */
function mountList(manifest = repoPaths.manifest) {
	const ids = repoPaths.resolveIds(manifest);
	const expand = (template) =>
		template.replace(/\{([\w.]+)\}/g, (_, id) => {
			if (!Object.hasOwn(ids, id)) throw new Error(`mounts: unknown path id "${id}".`);
			return ids[id];
		});
	const mounts = manifest.mounts || [];
	if (!Array.isArray(mounts)) throw new Error('mounts: must be a list.');
	return mounts.map((mount, index) => {
		if (typeof mount.to !== 'string' || !Array.isArray(mount.from) || !mount.from.length)
			throw new Error(`mounts[${index}]: needs a "to" path and a non-empty "from" list.`);
		return { to: expand(mount.to), from: mount.from.map(expand) };
	});
}

/**
 * Lists the files under a folder, recursively, as POSIX paths relative to it.
 * @param {string} root Absolute folder.
 * @returns {string[]} Sorted relative paths.
 */
function walkFiles(root) {
	const out = [];
	const visit = (dir, prefix) => {
		for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
			if (entry.name.startsWith('.')) continue;
			const rel = prefix ? `${prefix}/${entry.name}` : entry.name;
			if (entry.isDirectory()) {
				if (!SKIPPED_DIRS.has(entry.name)) visit(path.join(dir, entry.name), rel);
			} else if (entry.isFile()) out.push(rel);
		}
	};
	visit(root, '');
	return out.sort();
}

/**
 * Every mount file and the source file it copies.
 * @param {{to: string, from: string[]}[]} [mounts] The expanded mounts.
 * @param {string} [root] The repository root.
 * @returns {{source: string, mount: string}[]} Repository-relative POSIX paths.
 * @throws {Error} When a source is missing, lies inside a mount, or two sources
 * name the same mount file.
 */
function mountFiles(mounts = mountList(), root = repoPaths.REPO_ROOT) {
	const targets = mounts.map((m) => m.to);
	const byMount = new Map();
	for (const { to, from } of mounts)
		for (const source of from) {
			if (targets.some((t) => source === t || source.startsWith(`${t}/`)))
				throw new Error(`mounts: source ${source} lies inside a mount.`);
			const abs = path.join(root, source);
			if (!fs.existsSync(abs) || !fs.statSync(abs).isDirectory())
				throw new Error(`mounts: source folder ${source} does not exist.`);
			for (const rel of walkFiles(abs)) {
				const mount = `${to}/${rel}`;
				const file = `${source}/${rel}`;
				if (byMount.has(mount))
					throw new Error(
						`mounts: ${mount} is copied from both ${byMount.get(mount)} and ${file}.`
					);
				byMount.set(mount, file);
			}
		}
	return [...byMount]
		.map(([mount, source]) => ({ source, mount }))
		.sort((a, b) => (a.mount < b.mount ? -1 : 1));
}

/** The mount files, for the generator registry. */
function mountOutputs() {
	return mountFiles().map((f) => f.mount);
}

/**
 * Writes every mount and removes the files a mount folder must not hold.
 * @param {string} [root] The repository root.
 * @param {{to: string, from: string[]}[]} [mounts] The expanded mounts.
 * @returns {{written: string[], removed: string[]}} What changed.
 */
function writeMounts(root = repoPaths.REPO_ROOT, mounts = mountList()) {
	const files = mountFiles(mounts, root);
	const wanted = new Set(files.map((f) => f.mount));
	const written = [];
	const removed = [];
	for (const { source, mount } of files) {
		const from = path.join(root, source);
		const to = path.join(root, mount);
		const bytes = fs.readFileSync(from);
		const mode = fs.statSync(from).mode;
		if (fs.existsSync(to) && fs.readFileSync(to).equals(bytes) && fs.statSync(to).mode === mode)
			continue;
		fs.mkdirSync(path.dirname(to), { recursive: true });
		fs.writeFileSync(to, bytes);
		fs.chmodSync(to, mode);
		written.push(mount);
	}
	for (const { to } of mounts) {
		const abs = path.join(root, to);
		if (!fs.existsSync(abs)) continue;
		for (const rel of walkFiles(abs)) {
			const mount = `${to}/${rel}`;
			if (wanted.has(mount)) continue;
			fs.rmSync(path.join(root, mount));
			removed.push(mount);
		}
	}
	return { written, removed };
}

function main() {
	const { written, removed } = writeMounts();
	for (const file of written) console.log(`wrote ${file}`);
	for (const file of removed) console.log(`removed ${file}`);
	console.log(
		`build-module-mounts: ${mountOutputs().length} mount files, ${written.length} written, ${removed.length} removed`
	);
}

if (require.main === module) main();

module.exports = { mountList, mountFiles, mountOutputs, writeMounts };
