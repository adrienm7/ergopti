// tools/ci/release-media.cjs

/**
 * ==============================================================================
 * MODULE: Release Media CLI
 * DESCRIPTION:
 * Prints the release asset name of a medium the site plays from a GitHub
 * release (manifest/paths.json release_media), for the workflow steps that
 * upload and require it. The names come from the site's own resolver
 * (apps/site/src/web/lib/releaseMedia.js), so the job, the publication and
 * the page cannot disagree.
 *
 * USAGE: node tools/ci/release-media.cjs asset <id>
 * ==============================================================================
 */

'use strict';

const { pathToFileURL } = require('node:url');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/products.cjs').manifest;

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
		console.error('Usage: node tools/ci/release-media.cjs asset <id>');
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
