// tools/build/mounts/build-remote-mirrors.cjs

/**
 * ==============================================================================
 * MODULE: Remote Contract Mirrors
 * DESCRIPTION:
 * Installed apps and the commands users paste from the site read some folders
 * of this repository over raw.githubusercontent.com on a branch (restructure
 * plan section 1.6): the layout registry, the corpora, the Linux layout
 * installer's folder. manifest/paths.json lists them in `remote_contracts`
 * with the path those clients spell (`frozen`). Once a folder moves, this
 * generator keeps an exact copy of its tracked files at every frozen path, so
 * no installed client breaks before the D8 window closes and the contract is
 * dropped. While a folder has not moved it writes nothing.
 *
 * FEATURES & RATIONALE:
 * 1. Exact bytes: each mirror file is the tracked source file, copied.
 * 2. Owned set only: a stale mirror file (its source was deleted) is removed;
 *    nothing else under the frozen path is touched.
 * 3. One list: `mirrorOutputs()` feeds the generator registry, so the
 *    no-drift gate checks every mirror file.
 *
 * USAGE:  npm run gen (the registry runs this file once a contract moved)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');

/**
 * The mirror pairs: every frozen path of a contract whose folder moved.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {{id: string, source: string, frozen: string}[]}
 */
function mirrorPairs(manifest = repoPaths.manifest) {
	const ids = repoPaths.resolveIds(manifest);
	const pairs = [];
	for (const [id, contract] of Object.entries(manifest.remote_contracts || {})) {
		if (!Object.hasOwn(ids, id)) throw new Error(`remote_contracts names unknown path id "${id}".`);
		for (const frozen of contract.frozen)
			if (frozen !== ids[id]) pairs.push({ id, source: ids[id], frozen });
	}
	return pairs;
}

/**
 * Every mirror file and the tracked file it copies.
 * @param {string[]} [tracked] Repository-relative tracked files.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {{source: string, mirror: string}[]}
 */
function mirrorFiles(
	tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']),
	manifest = repoPaths.manifest
) {
	const out = [];
	for (const pair of mirrorPairs(manifest))
		for (const file of tracked)
			if (file.startsWith(`${pair.source}/`))
				out.push({ source: file, mirror: pair.frozen + file.slice(pair.source.length) });
	return out;
}

/** The mirror files, for the generator registry. */
function mirrorOutputs() {
	return mirrorPairs().length ? mirrorFiles().map((f) => f.mirror) : [];
}

function main() {
	const tracked = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z']);
	const files = mirrorFiles(tracked);
	const wanted = new Set(files.map((f) => f.mirror));
	for (const { source, mirror } of files) {
		const from = path.join(repoPaths.REPO_ROOT, source);
		const to = path.join(repoPaths.REPO_ROOT, mirror);
		const bytes = fs.readFileSync(from);
		if (fs.existsSync(to) && fs.readFileSync(to).equals(bytes)) continue;
		fs.mkdirSync(path.dirname(to), { recursive: true });
		fs.writeFileSync(to, bytes);
		fs.chmodSync(to, fs.statSync(from).mode);
		console.log(`wrote ${mirror}`);
	}
	// Drop a mirror file whose source is gone, inside the frozen folders only.
	for (const pair of mirrorPairs())
		for (const file of tracked)
			if (file.startsWith(`${pair.frozen}/`) && !wanted.has(file)) {
				fs.rmSync(path.join(repoPaths.REPO_ROOT, file));
				console.log(`removed ${file}`);
			}
}

if (require.main === module) main();

module.exports = { mirrorPairs, mirrorFiles, mirrorOutputs };
