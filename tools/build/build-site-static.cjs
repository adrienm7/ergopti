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
 * 3. Fail fast: two entries publishing the same URL, an unknown id, an
 *    entry with no file or a missing build-time file stop the build.
 * 4. Build-time files: an entry's `generated` list names the untracked files a
 *    build step writes into its folder first (the branch writer of predev and
 *    prebuild writes version.json), copied when present and refused when absent.
 * 5. Kept URLs: an entry's `path` narrows it to one folder below its root or
 *    anchor, a `*` segment matching any one folder, so a folder whose inside
 *    was reorganised still serves each old URL from the file's new place (the
 *    corpus's original/ and frequency/ from its language folders).
 *
 * USAGE:  npm run build (predev and prebuild run this file)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { gitPaths } = require('../lib/git-paths.cjs');
const { globToRegExp } = require('../lib/literal-ratchet.cjs');

/** The generated public tree, ignored by Git (manifest/paths.json public_tree). */
const OUTPUT_REL = repoPaths.manifest.public_tree;
if (typeof OUTPUT_REL !== 'string' || !OUTPUT_REL.startsWith('.'))
	throw new Error('manifest/paths.json public_tree must name a hidden, ignored folder.');

/**
 * What one public entry publishes: the tracked files below its root or
 * anchor, or below the folder its `path` names there, where a `*` segment
 * stands for any one folder (each language of the corpus), minus its exclude
 * globs.
 * @param {{from: string, path?: string, exclude?: string[]}} entry A public map entry.
 * @param {Record<string, string>} ids The resolved path ids.
 * @returns {{folder: string, inner: (file: string) => string | null}} The
 *   entry's folder as written (with any `*`), and the URL suffix of a file it
 *   publishes, null for any other file.
 * @throws {Error} On an unknown id or a path that is empty, climbs or ends in a slash.
 */
function entryFiles(entry, ids) {
	if (!Object.hasOwn(ids, entry.from)) throw new Error(`public: unknown path id "${entry.from}".`);
	const segments = entry.path === undefined ? [] : String(entry.path).split('/');
	if (
		entry.path !== undefined &&
		(typeof entry.path !== 'string' ||
			segments.some((segment) => !/^(\*|[\w-][\w.-]*)$/.test(segment)))
	)
		throw new Error(`public: "${entry.from}" has an invalid path "${entry.path}".`);
	const folder = [ids[entry.from], ...segments].join('/');
	const escape = (segment) =>
		segment === '*' ? '[^/]+' : segment.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
	const below = new RegExp(`^${folder.split('/').map(escape).join('/')}/(.+)$`);
	const exclude = (entry.exclude || []).map(globToRegExp);
	return {
		folder,
		inner(file) {
			const match = below.exec(file);
			if (!match || exclude.some((re) => re.test(match[1]))) return null;
			return match[1];
		}
	};
}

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
		const { folder, inner } = entryFiles(entry, ids);
		const prefix = entry.url ? entry.url.replace(/\/?$/, '/') : '';
		let count = 0;
		for (const file of tracked) {
			const suffix = inner(file);
			if (suffix === null) continue;
			const url = prefix + suffix;
			if (byUrl.has(url) && byUrl.get(url) !== file)
				throw new Error(`public: ${url} is published by both ${byUrl.get(url)} and ${file}.`);
			byUrl.set(url, file);
			count++;
		}
		if (entry.generated && folder.split('/').includes('*'))
			throw new Error(`public: ${folder} cannot hold generated files.`);
		for (const name of entry.generated || []) {
			const url = prefix + name;
			if (byUrl.has(url)) throw new Error(`public: ${url} is both tracked and generated.`);
			byUrl.set(url, `${folder}/${name}`);
		}
		if (!count) throw new Error(`public: "${folder}" publishes no file.`);
	}
	return [...byUrl]
		.map(([url, source]) => ({ url, source }))
		.sort((a, b) => (a.url < b.url ? -1 : 1));
}

/**
 * The URL path the site serves a repository file at, through the public map.
 * @param {string} file Repository-relative POSIX path.
 * @param {object} [manifest] A paths manifest (defaults to the committed one).
 * @returns {string} URL path without a leading slash.
 * @throws {Error} When no public entry publishes the file.
 */
function publicUrl(file, manifest = repoPaths.manifest) {
	const ids = repoPaths.resolveIds(manifest);
	for (const entry of manifest.public) {
		const suffix = entryFiles(entry, ids).inner(file);
		if (suffix === null) continue;
		return (entry.url ? entry.url.replace(/\/?$/, '/') : '') + suffix;
	}
	throw new Error(`public: ${file} is not published by the public map.`);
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
		if (!fs.existsSync(path.join(root, source)))
			throw new Error(`build-site-static: ${source} is missing; run its build step first.`);
		fs.copyFileSync(path.join(root, source), target);
	}
	console.log(`build-site-static: ${files.length} files in ${OUTPUT_REL}/`);
}

if (require.main === module) main();

module.exports = { OUTPUT_REL, entryFiles, publicFiles, publicUrl };
