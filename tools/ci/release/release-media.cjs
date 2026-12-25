// tools/ci/release/release-media.cjs

/**
 * ==============================================================================
 * MODULE: Release Media CLI
 * DESCRIPTION:
 * Prints the release asset name of a medium the site plays from a GitHub
 * release (release_media in the paths manifest), for the workflow steps that
 * upload and require it. The names come from the site's own resolver
 * (the site library releaseMedia.js), so the job, the publication and
 * the page cannot disagree.
 *
 * USAGE: node release-media.cjs asset <id>, from this folder
 * ==============================================================================
 */

'use strict';

const { pathToFileURL } = require('node:url');
const repoPaths = require('../../lib/repo-paths.cjs');
const products = require('../../lib/product/products.cjs').manifest;

/**
 * The release asset name of a medium.
 * @param {string} id A key of release_media.
 * @returns {Promise<string>}
 */
async function assetName(id) {
	const { releaseAsset } = await import(
		pathToFileURL(repoPaths.abs('site.lib', 'releaseMedia.js')).href
	);
	return releaseAsset(repoPaths.manifest, products, id);
}

if (require.main === module) {
	const [command, id] = process.argv.slice(2);
	if (command !== 'asset' || !id) {
		console.error(
			`Usage: node ${require('node:path').relative(repoPaths.REPO_ROOT, __filename)} asset <id>`
		);
		process.exit(2);
	}
	assetName(id).then(
		(name) => console.log(name),
		(error) => {
			console.error(`release-media: ${error.message}`);
			process.exit(1);
		}
	);
}

module.exports = { assetName };
