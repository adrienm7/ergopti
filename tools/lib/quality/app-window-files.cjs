// tools/lib/quality/app-window-files.cjs

/**
 * ==============================================================================
 * MODULE: App Window Files
 * DESCRIPTION:
 * Tells whether a file is part of a page the app opens in the system's own
 * WebView: the shared pages, the package sources whose mount copies them there,
 * and what the pages of the phone applications carry. Those pages run on engines years older than a visitor's browser, so
 * the quality gates ask different things of them than of the website.
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { mountList } = require('../../build/build-module-mounts.cjs');
const { served } = require('../../build/phone-pages.cjs');
const repoPaths = require('../repo-paths.cjs');

const PAGES = repoPaths.rel('ergoptia.shared', 'ui');

/** Whether a path is a folder's own or stands under it. */
const within = (file, folder) => file === folder || file.startsWith(`${folder}/`);

const SOURCES = mountList()
	.filter(({ to }) => within(to, PAGES))
	.flatMap(({ from }) => from);

const PHONE = served().map((file) =>
	path.relative(repoPaths.REPO_ROOT, file).split(path.sep).join('/')
);

/**
 * Whether a page the app opens is made of this file.
 * @param {string} rel Repository-relative POSIX path.
 * @returns {boolean}
 */
function isAppWindowFile(rel) {
	return [PAGES, ...SOURCES, ...PHONE].some((folder) => within(rel, folder));
}

module.exports = { isAppWindowFile };
