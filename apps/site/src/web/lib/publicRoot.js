// apps/site/src/web/lib/publicRoot.js

/**
 * ==============================================================================
 * MODULE: Public Root
 * DESCRIPTION:
 * The public URL of a folder of the repository, read from the public map of
 * manifest/paths.json: the first entry that publishes the folder, as the site's
 * public tree builder (tools/build/build-site-static.cjs, publicUrl) decides for
 * each of its files. A folder outside the static root keeps its URL through
 * its own entry (the layout registry, the corpus), so the site never assumes
 * that a served folder sits under the static root.
 * ==============================================================================
 */

/**
 * A manifest root or anchor as a repository path, its {references} resolved.
 * @param {object} manifest The parsed manifest/paths.json.
 * @param {string} id A root or anchor id.
 * @returns {string}
 */
export function manifestPath(manifest, id) {
	const value = manifest.roots[id] ?? manifest.anchors[id];
	if (value === undefined) throw new Error(`The manifest has no path ${id}`);
	return value.replace(/\{([\w.]+)\}/g, (all, name) => manifestPath(manifest, name));
}

/**
 * The public URL of a manifest root or anchor, without a trailing slash ('' at
 * the site root).
 * @param {object} manifest The parsed manifest/paths.json.
 * @param {string} id A root or anchor id.
 * @returns {string}
 * @throws {Error} When no entry of the public map publishes the folder.
 */
export function publicRoot(manifest, id) {
	const root = manifestPath(manifest, id);
	for (const entry of manifest.public) {
		// An entry with a * segment publishes several folders under one URL.
		if (typeof entry.path === 'string' && entry.path.includes('*')) continue;
		const from = manifestPath(manifest, entry.from);
		const base = entry.path ? `${from}/${entry.path}` : from;
		if (root !== base && !root.startsWith(`${base}/`)) continue;
		const suffix = root.slice(base.length + 1);
		return [entry.url, suffix].filter((part) => part !== '').join('/');
	}
	throw new Error(`The ${id} path is not public: ${root}`);
}
