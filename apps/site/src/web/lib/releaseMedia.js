// apps/site/src/web/lib/releaseMedia.js

/**
 * ==============================================================================
 * MODULE: Release Media
 * DESCRIPTION:
 * The files the site plays from a GitHub release instead of serving them (the
 * promotional film): their asset names and download URLs, read from the
 * release_media and release_download entries of manifest/paths.json, with the
 * product names of manifest/products.json. One source for the release job
 * that uploads the file, the publication that requires it and the page that
 * plays it, so none of them types the name.
 * ==============================================================================
 */

/**
 * The release asset name of a release medium.
 * @param {object} paths The parsed manifest/paths.json.
 * @param {object} products The parsed manifest/products.json.
 * @param {string} id A key of paths.release_media.
 * @returns {string}
 * @throws {Error} On an unknown medium or an unknown product field.
 */
export function releaseAsset(paths, products, id) {
	const template = paths.release_media?.[id];
	if (typeof template !== 'string')
		throw new Error(`manifest/paths.json has no release medium ${id}`);
	return template.replace(/\{(\w+)\.(\w+)\}/g, (all, product, field) => {
		const value = products.products?.[product]?.current?.[field];
		if (typeof value !== 'string' || !value)
			throw new Error(`manifest/products.json has no ${product}.${field} for ${id}`);
		return value;
	});
}

/**
 * The download URL of a release medium in the release of a tag.
 * @param {object} paths The parsed manifest/paths.json.
 * @param {object} products The parsed manifest/products.json.
 * @param {string} id A key of paths.release_media.
 * @param {string} tag The release tag.
 * @returns {string}
 * @throws {Error} On an empty tag or a template without {tag} and {asset}.
 */
export function releaseMediaUrl(paths, products, id, tag) {
	if (typeof tag !== 'string' || !tag) throw new Error(`No release tag for ${id}`);
	const template = paths.release_download;
	if (typeof template !== 'string' || !template.includes('{tag}') || !template.includes('{asset}'))
		throw new Error('manifest/paths.json release_download needs {tag} and {asset}');
	return template
		.replace('{tag}', encodeURIComponent(tag))
		.replace('{asset}', encodeURIComponent(releaseAsset(paths, products, id)));
}
