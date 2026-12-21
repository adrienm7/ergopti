// apps/site/src/web/lib/server/pages.server.js

/**
 * ==============================================================================
 * MODULE: Site Page List — Build-Time Route Census
 * DESCRIPTION:
 * The paths of every page the build prerenders, read from the route files
 * themselves: the sitemap lists them, so a new page is in it the moment its
 * folder exists. Former addresses (LEGACY_PAGES) are redirects, not pages,
 * and stay out; a parameterised route lists the values its `entries` gives.
 * ==============================================================================
 */

import { LEGACY_PAGES } from '#lib/js/siteNavigation.js';

/** Every page component of the site, keyed by its file path. */
const PAGE_FILES = import.meta.glob('/apps/site/src/web/routes/**/+page.svelte');

/**
 * The URL path of a route file, or null for a route with parameters.
 * @param {string} file A key of PAGE_FILES.
 * @returns {string | null} The page path.
 */
function routePath(file) {
	const inner = file.replace(/^.*\/routes/, '').replace(/\/\+page\.svelte$/, '');
	// Route groups « (name) » do not appear in the URL.
	const path = inner.replace(/\/\([^)]+\)/g, '') || '/';
	return path.includes('[') ? null : path;
}

/**
 * The paths of every prerendered page.
 * @param {Record<string, string[]>} [dynamic] For a parameterised route such
 *   as `/developpeurs/[slug]`, the concrete paths its `entries` produce.
 * @returns {string[]} The sorted page paths, redirects left out.
 */
export function pagePaths(dynamic = {}) {
	const paths = Object.keys(PAGE_FILES)
		.map(routePath)
		.filter((path) => path !== null && !Object.hasOwn(LEGACY_PAGES, path));
	return [...new Set([...paths, ...Object.values(dynamic).flat()])].sort();
}
