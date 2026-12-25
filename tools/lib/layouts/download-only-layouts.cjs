// tools/lib/layouts/download-only-layouts.cjs

/**
 * ==============================================================================
 * MODULE: Download-Only Layouts
 * DESCRIPTION:
 * The registry layouts the app downloads and no installer holds, because their
 * licence refuses commercial use: the index marks them distribution "download".
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../repo-paths.cjs');

/**
 * Tells the files of the download-only layouts from every other path.
 * @param {string} registry The registry's repository-relative folder.
 * @returns {(file: string) => boolean} Whether a repository-relative path is one of them.
 */
function filesOf(registry) {
	const index = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, registry, 'index.json'), 'utf8'));
	const folders = index.layouts
		.filter((layout) => layout.distribution === 'download')
		.map((layout) => `${registry}/${layout.id}/`);
	return (file) => folders.some((folder) => file.startsWith(folder));
}

module.exports = Object.freeze({ filesOf });
