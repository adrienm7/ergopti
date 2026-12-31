// tools/build/site/build-site-static.cjs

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
 * 6. Lighter scripts: the shared pages' own scripts are written as they are
 *    read in the repository, comments and indentation included, half of what
 *    a visitor of the Lab downloads. The published copy drops both and
 *    renames nothing, since these classic scripts find each other by their
 *    global names. The app keeps the readable files.
 * 7. A Lab page's strings, not the application's: site-locale-packs.cjs.
 * 8. The typing pages read the library's layouts when one is chosen:
 *    site-layout-library.cjs.
 * 9. The library's default ranking, computed here: site-library-ranking.cjs.
 * 10. The registry's index with its layouts inside: site-registry-index.cjs.
 * 11. A Lab page's small files joined: site-page-bundles.cjs.
 *
 * USAGE:  npm run build (predev and prebuild run this file)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const { gitPaths } = require('../../lib/host/git-paths.cjs');
const { globToRegExp } = require('../../lib/quality/literal-ratchet.cjs');
const { LAB_PAGES, localePacks } = require('./site-locale-packs.cjs');
const { layoutLibrary } = require('./site-layout-library.cjs');
const { libraryRanking } = require('./site-library-ranking.cjs');
const { pageBundles } = require('./site-page-bundles.cjs');
const { registryIndex } = require('./site-registry-index.cjs');

/** The generated public tree, ignored by Git (manifest/paths.json public_tree). */
const OUTPUT_REL = repoPaths.manifest.public_tree;
if (typeof OUTPUT_REL !== 'string' || !OUTPUT_REL.startsWith('.'))
	throw new Error('manifest/paths.json public_tree must name a hidden, ignored folder.');

const BYTES_PER_KB = 1000;
/** The shared pages of the app and the Lab, whose scripts are published compact. */
const PAGES_REL = repoPaths.rel('lab.ui');
// A vendored library is published as its authors distribute it, licence included.
const VENDOR_REL = `${PAGES_REL}/vendor/`;

/**
 * Whether a published file is one of the shared pages' own scripts.
 * @param {string} source Repository-relative path.
 * @returns {boolean}
 */
function isPageScript(source) {
	return (
		source.startsWith(`${PAGES_REL}/`) && source.endsWith('.js') && !source.startsWith(VENDOR_REL)
	);
}

/**
 * A classic script without its comments and spacing: the same statements,
 * the same names.
 * @param {string} name The script's path, for an error.
 * @param {string} text Its source.
 * @returns {Promise<string>} The compact script.
 * @throws {Error} When the script does not parse.
 */
async function compactScript(name, text) {
	const { minify } = await import('vite');
	const { code, errors } = await minify(name, text, {
		module: false,
		compress: false,
		mangle: false,
		codegen: { removeWhitespace: true }
	});
	if (errors.length > 0)
		throw new Error(`build-site-static: ${name} does not parse: ${errors[0].message}`);
	return code;
}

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

async function main() {
	const root = repoPaths.REPO_ROOT;
	const tracked = gitPaths(root, ['ls-files', '-z']);
	const files = publicFiles(tracked);
	const out = path.join(root, OUTPUT_REL);
	fs.rmSync(out, { recursive: true, force: true });
	let saved = 0;
	for (const { url, source } of files) {
		const target = path.join(out, url);
		fs.mkdirSync(path.dirname(target), { recursive: true });
		if (!fs.existsSync(path.join(root, source)))
			throw new Error(`build-site-static: ${source} is missing; run its build step first.`);
		if (!isPageScript(source)) {
			fs.copyFileSync(path.join(root, source), target);
			continue;
		}
		const text = fs.readFileSync(path.join(root, source), 'utf8');
		const compact = await compactScript(source, text);
		fs.writeFileSync(target, compact);
		saved += text.length - compact.length;
	}
	// The Lab pages' own strings and layouts, beside the shared tree's published files.
	const shared = path.posix.dirname(publicUrl(`${PAGES_REL}/i18n.js`, repoPaths.manifest));
	const made = localePacks();
	for (const step of [layoutLibrary, libraryRanking])
		for (const [file, text] of step((page) => made.get(`ui/${page}/index.html`)))
			made.set(file, text);
	const write = (target, text) => {
		fs.mkdirSync(path.dirname(target), { recursive: true });
		fs.writeFileSync(target, text);
	};
	const tree = path.join(out, shared, '..');
	for (const [file, text] of made) write(path.join(tree, file), text);
	// Last: a bundle holds what the steps above published.
	const published = (file) => fs.readFileSync(path.join(tree, file), 'utf8');
	for (const [file, text] of pageBundles(LAB_PAGES, published)) write(path.join(tree, file), text);
	const { source: index, text: layouts } = registryIndex();
	write(path.join(out, publicUrl(index)), layouts);
	console.log(
		`build-site-static: ${files.length} files in ${OUTPUT_REL}/, ${Math.round(saved / BYTES_PER_KB)} KB of comments and spacing left out`
	);
}

if (require.main === module)
	main().catch((error) => {
		console.error(error);
		process.exitCode = 1;
	});

module.exports = { OUTPUT_REL, compactScript, entryFiles, isPageScript, publicFiles, publicUrl };
