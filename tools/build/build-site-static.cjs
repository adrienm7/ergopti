// tools/build/build-site-static.cjs

/**
 * ==============================================================================
 * MODULE: Site Public Tree
 * DESCRIPTION:
 * Assembles `.site-static/`, the folder SvelteKit publishes verbatim
 * (`kit.files.assets`), from the `public` map of manifest/paths.json: each
 * entry copies the tracked files of one root or anchor under a URL prefix,
 * minus its exclude globs (restructure plan section 4, option D). The public
 * URLs are a contract of this map, not of the repository folders, so a folder
 * move edits the map's source and every URL stays.
 *
 * FEATURES & RATIONALE:
 * 1. Copies, never links: a junction inside a worktree is what
 *    `git worktree remove` follows and empties.
 * 2. Tracked files only: build output, caches and untracked scratch files
 *    never reach the published site.
 * 3. Fail fast: two entries publishing the same URL, an unknown id or an
 *    entry with no file stop the build.
 *
 * USAGE:  node tools/build/build-site-static.cjs   (run by predev and prebuild)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { globToRegExp } = require('../lib/literal-ratchet.cjs');

/** The generated public tree, ignored by Git. */
const OUTPUT_REL = '.site-static';

/**
 * Every published file: its URL path and its tracked source.
 * @param {string[]} tracked Repository-relative tracked files.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {{url: string, source: string}[]}
 */
function publicFiles(tracked, manifest = repoPaths.manifest) {
	const ids = repoPaths.resolveIds(manifest);
	const entries = manifest.public;
	if (!Array.isArray(entries) || !entries.length)
		throw new Error('manifest/paths.json declares no public map.');
	const byUrl = new Map();
	for (const entry of entries) {
		if (!Object.hasOwn(ids, entry.from))
			throw new Error(`public: unknown path id "${entry.from}".`);
		const from = ids[entry.from];
		const prefix = entry.url ? entry.url.replace(/\/?$/, '/') : '';
		const exclude = (entry.exclude || []).map(globToRegExp);
		let count = 0;
		for (const file of tracked) {
			if (!file.startsWith(`${from}/`)) continue;
			const inner = file.slice(from.length + 1);
			if (exclude.some((re) => re.test(inner))) continue;
			const url = prefix + inner;
			if (byUrl.has(url) && byUrl.get(url) !== file)
				throw new Error(`public: ${url} is published by both ${byUrl.get(url)} and ${file}.`);
			byUrl.set(url, file);
			count++;
		}
		if (!count) throw new Error(`public: "${entry.from}" publishes no file.`);
	}
	return [...byUrl]
		.map(([url, source]) => ({ url, source }))
		.sort((a, b) => (a.url < b.url ? -1 : 1));
}

function main() {
	const root = repoPaths.REPO_ROOT;
	const tracked = gitPaths(root, ['ls-files', '-z']);
	const files = publicFiles(tracked);
	const out = path.join(root, OUTPUT_REL);
	fs.rmSync(out, { recursive: true, force: true });
	for (const { url, source } of files) {
		const target = path.join(out, url);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.copyFileSync(path.join(root, source), target);
	}
	console.log(`build-site-static: ${files.length} files in ${OUTPUT_REL}/`);
}

if (require.main === module) main();

module.exports = { OUTPUT_REL, publicFiles };
