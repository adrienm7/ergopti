// tools/ci/scope/page-sources.cjs

/**
 * ==============================================================================
 * MODULE: Page Sources
 * DESCRIPTION:
 * The changed files the pages of the site are built from, for the local site gate.
 *
 * FEATURES & RATIONALE:
 * 1. The verdicts are the planner's own (classifySiteFile): a file CI builds the site
 *    for by its place is one here too.
 * 2. Narrower on purpose: CI runs the site jobs for any tool or data that may reach a
 *    page, on machines of their own; the gate takes minutes before a push.
 * ==============================================================================
 */

'use strict';

const { rel } = require('#paths');

// The verdicts of classifySiteFile that name a file a page is built from.
const PAGE_REASONS = ['site source', 'read by a site source', 'site build configuration'];

/**
 * Whether a changed file is one the site's pages are built from. Narrower than
 * classifySiteFile: CI runs the site jobs for any file that may reach a page, tools
 * and data included; the local site gate, which takes minutes, for the pages' own.
 * @param {string} file Changed file.
 * @param {object} planner change-impact.cjs, which loads the gates that load this module.
 * @param {(file: string) => boolean} siteRead See its classifySiteFile.
 * @returns {boolean}
 */
function isPageSource(file, { WEB_ASSET, classifySiteFile }, siteRead) {
	if (file.split('/').includes('tests')) return false;
	const { site, reason } = classifySiteFile(file, { siteClosure: new Set(), siteRead });
	return (
		site &&
		(PAGE_REASONS.includes(reason) ||
			(WEB_ASSET.test(file) && file.includes('/') && !file.startsWith(rel('tools') + '/')))
	);
}

/**
 * The changed files the site's pages are built from. What the pages read is only
 * searched when no file answers by its place alone, since the search takes seconds.
 * @param {string[]} files Changed files.
 * @param {object} planner change-impact.cjs.
 * @param {(files: string[]) => (file: string) => boolean} [readPort] Test seam.
 * @returns {string[]}
 */
function pageSources(files, planner, readPort = readPortOf(planner)) {
	const certain = files.filter((file) => isPageSource(file, planner, () => false));
	if (certain.length > 0) return certain;
	const possible = files.filter((file) => isPageSource(file, planner, () => true));
	if (possible.length === 0) return [];
	const siteRead = readPort(possible);
	return possible.filter((file) => isPageSource(file, planner, siteRead));
}

/** What the site's sources read among some files. */
const readPortOf = (planner) => (files) =>
	planner.siteReadPort(files, planner.treeClosures().siteClosure);

module.exports = { pageSources };
