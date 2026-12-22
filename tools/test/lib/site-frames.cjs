// tools/test/lib/site-frames.cjs

/**
 * ==============================================================================
 * MODULE: Site Frames
 * DESCRIPTION:
 * Says which frame a page of the site has: the new one (the (site) route group,
 * documents without a client app) or the former one (LegacyShell). It reads the
 * route files, never the built page, so a page that lost its frame is still
 * judged by the rules of the frame it should have.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

const GROUP = path.join(repoPaths.abs('site.routes'), '(site)');

/** The folder of the pages that exist in every language, and what stands for it in an address. */
const LANGUAGE = '[[lang=language]]';
const TRANSLATIONS = ['fr'];

/** The routes of the new frame in every language, a parameter kept as « [name] ». */
function newRoutes() {
	return fs
		.readdirSync(GROUP, { recursive: true })
		.filter((file) => path.basename(file) === '+page.svelte')
		.map((file) => path.dirname(file).split(path.sep))
		.map((segments) => segments.filter((segment) => segment !== '.'))
		.flatMap((segments) =>
			segments[0] === LANGUAGE
				? [[], ...TRANSLATIONS.map((code) => [code])].map((code) => [...code, ...segments.slice(1)])
				: [segments]
		);
}

const ROUTES = newRoutes();

/**
 * Whether a page belongs to the new frame.
 * @param {string} route A site address, without its base path; a query or an anchor is ignored.
 * @returns {boolean} True for a page of the (site) route group.
 */
function isNewPage(route) {
	const parts = route.split(/[?#]/)[0].split('/').filter(Boolean);
	return ROUTES.some(
		(segments) =>
			segments.length === parts.length &&
			segments.every((segment, i) => /^\[.+\]$/.test(segment) || segment === parts[i])
	);
}

module.exports = { isNewPage };
