// tools/build/mounts/build-module-mounts.cjs

/**
 * ==============================================================================
 * MODULE: Module Mounts
 * DESCRIPTION:
 * A package under packages/ can hold code the app tree still serves from its
 * old folder: the three WebView hosts open pages under common/ui, inline or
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
 *    A file mount (one source file, copied to `to` itself) owns that file
 *    only, so a single script can join a folder other code still holds.
 * 3. Fail fast: an unknown path id, a missing source folder, two sources
 *    naming the same mount file, or a source inside a mount stop the run.
 * 4. One list: `mountOutputs()` feeds the generator registry, so the no-drift
 *    gate refuses a mount edited by hand.
 * 5. Two passes: this file writes the mounts of hand-edited sources and runs
 *    first, so every generator that still reads a mounted path reads the
 *    package's current bytes; build-generated-mounts.cjs writes the mounts
 *    marked `generated` (a package's _generated/ folder) and runs last, after
 *    the generators that fill them.
 *
 * 6. The command also writes the module roots table (build-module-roots.cjs),
 *    the same mounts as the Lua resolver reads them.
 *
 * USAGE:  npm run gen (the registry runs this file), or node this file
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../../lib/repo-paths.cjs');
const moduleRoots = require('./build-module-roots.cjs');

/** Folder names a scratch walk never enters, besides dot folders. */
const SKIPPED_DIRS = new Set(['node_modules']);

/**
 * The declared mounts, their templates expanded.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {{to: string, from: string[], generated: boolean}[]} Repository-relative
 * POSIX paths, and whether the sources are generator outputs.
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
		if (mount.generated !== undefined && typeof mount.generated !== 'boolean')
			throw new Error(`mounts[${index}]: "generated" must be true or false.`);
		return {
			to: expand(mount.to),
			from: mount.from.map(expand),
			generated: mount.generated === true
		};
	});
}

/**
 * Reads the folders of one checkout: the files under each that Git tracks or
 * would track, as sorted POSIX paths relative to it. Ignored files (a runtime
 * cache beside a mounted file, a Python bytecode folder inside a package) are
 * neither copied nor removed. Outside a Git work tree (the gate's scratch runs)
 * every file counts. Git answers once for the whole tree: asked for each of the
 * hundreds of mounted folders, it took most of a pass, and every tool that reads
 * the generator registry waited for it.
 * @param {string} root The repository root.
 * @returns {(dir: string) => string[]} The files of a repository-relative POSIX folder.
 */
function folderReader(root) {
	const git = spawnSync('git', ['ls-files', '-z', '--cached', '--others', '--exclude-standard'], {
		maxBuffer: 256 * 1024 * 1024,
		cwd: root,
		encoding: 'utf8'
	});
	if (git.status !== 0) return (dir) => walkFolder(path.join(root, dir));
	const known = [...new Set(git.stdout.split('\0'))].filter(Boolean).sort();
	return (dir) => {
		const prefix = `${dir}/`;
		const files = [];
		for (let index = firstAtOrAfter(known, prefix); known[index]?.startsWith(prefix); index += 1)
			if (fs.existsSync(path.join(root, known[index])))
				files.push(known[index].slice(prefix.length));
		return files;
	};
}

/** The index of the first sorted text that does not come before another. */
function firstAtOrAfter(sorted, text) {
	let low = 0;
	let high = sorted.length;
	while (low < high) {
		const middle = (low + high) >> 1;
		if (sorted[middle] < text) low = middle + 1;
		else high = middle;
	}
	return low;
}

/** Every file under a folder no Git answers for, sorted. */
function walkFolder(abs) {
	const out = [];
	const visit = (folder, prefix) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			if (entry.name.startsWith('.')) continue;
			const rel = prefix ? `${prefix}/${entry.name}` : entry.name;
			if (entry.isDirectory()) {
				if (!SKIPPED_DIRS.has(entry.name)) visit(path.join(folder, entry.name), rel);
			} else if (entry.isFile()) out.push(rel);
		}
	};
	visit(abs, '');
	return out.sort();
}

/**
 * Every mount file and the source file it copies.
 * @param {{to: string, from: string[]}[]} [mounts] The expanded mounts.
 * @param {string} [root] The repository root.
 * @param {(dir: string) => string[]} [filesOf] The folders of that root, read once by a caller of several passes.
 * @returns {{source: string, mount: string}[]} Repository-relative POSIX paths.
 * @throws {Error} When a source is missing, lies inside a mount, or two sources
 * name the same mount file.
 */
function mountFiles(
	mounts = mountList(),
	root = repoPaths.REPO_ROOT,
	filesOf = folderReader(root)
) {
	const targets = mounts.map((m) => m.to);
	const byMount = new Map();
	for (const { to, from } of mounts)
		for (const source of from) {
			if (targets.some((t) => source === t || source.startsWith(`${t}/`)))
				throw new Error(`mounts: source ${source} lies inside a mount.`);
			const abs = path.join(root, source);
			if (!fs.existsSync(abs)) throw new Error(`mounts: source ${source} does not exist.`);
			const single = fs.statSync(abs).isFile();
			if (single && from.length !== 1)
				throw new Error(`mounts: the file mount ${to} takes exactly one source file.`);
			// A file source is mounted at `to` itself; a folder spreads under it.
			for (const rel of single ? [''] : filesOf(source)) {
				const mount = single ? to : `${to}/${rel}`;
				const file = single ? source : `${source}/${rel}`;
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

/**
 * The mounts one pass writes.
 * @param {{to: string, from: string[], generated: boolean}[]} mounts The expanded mounts.
 * @param {'sources' | 'generated'} pass The pass.
 * @returns {{to: string, from: string[], generated: boolean}[]}
 */
function passMounts(mounts, pass) {
	if (pass !== 'sources' && pass !== 'generated')
		throw new Error(`mounts: unknown pass "${pass}".`);
	return mounts.filter((m) => m.generated === (pass === 'generated'));
}

/**
 * The mount files one pass writes, for the generator registry.
 * @param {'sources' | 'generated'} pass The pass.
 * @returns {string[]}
 */
function mountOutputs(pass) {
	return mountFiles(passMounts(mountList(), pass)).map((f) => f.mount);
}

/**
 * Writes the mounts of one pass and removes the files their folders must not
 * hold. A file any mount names is kept, so a pass never removes a nested
 * mount's files.
 * @param {string} [root] The repository root.
 * @param {{to: string, from: string[], generated: boolean}[]} [all] Every expanded mount.
 * @param {'sources' | 'generated'} [pass] The pass; every mount when omitted.
 * @returns {{written: string[], removed: string[]}} What changed.
 */
function writeMounts(root = repoPaths.REPO_ROOT, all = mountList(), pass = undefined) {
	const mounts = pass === undefined ? all : passMounts(all, pass);
	const filesOf = folderReader(root);
	const files = mountFiles(mounts, root, filesOf);
	const wanted = new Set(mountFiles(all, root, filesOf).map((f) => f.mount));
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
	for (const { to, from } of mounts) {
		const abs = path.join(root, to);
		// A file mount owns its one file; only a folder mount owns its folder.
		if (!fs.existsSync(abs) || !fs.statSync(path.join(root, from[0])).isDirectory()) continue;
		for (const rel of filesOf(to)) {
			const mount = `${to}/${rel}`;
			if (wanted.has(mount)) continue;
			fs.rmSync(path.join(root, mount));
			removed.push(mount);
		}
	}
	return { written, removed };
}

/**
 * Runs one pass and reports what it changed.
 * @param {'sources' | 'generated'} pass The pass.
 * @returns {void}
 */
function runPass(pass) {
	const { written, removed } = writeMounts(repoPaths.REPO_ROOT, mountList(), pass);
	for (const file of written) console.log(`wrote ${file}`);
	for (const file of removed) console.log(`removed ${file}`);
	console.log(
		`module mounts (${pass}): ${mountOutputs(pass).length} files, ${written.length} written, ${removed.length} removed`
	);
}

if (require.main === module) {
	runPass('sources');
	// The Lua resolver's table of the same mounts, so the two cannot disagree. Only
	// the command writes it: a caller of runPass may run it on a scratch tree.
	if (moduleRoots.write(mountList(), repoPaths.REPO_ROOT))
		console.log(`wrote ${moduleRoots.OUTPUT}`);
}

/** The module roots table the sources pass writes beside the mounts. */
const ROOTS_OUTPUT = moduleRoots.OUTPUT;

module.exports = {
	mountList,
	mountFiles,
	mountOutputs,
	passMounts,
	writeMounts,
	runPass,
	ROOTS_OUTPUT
};
